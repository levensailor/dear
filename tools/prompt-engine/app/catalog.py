"""Modal metadata for every component. The Swift app renders these specs; the backend validates against models.py."""

from __future__ import annotations

from typing import Any

from . import options as o
from .models import (
    CatalogResponse,
    ComponentSpec,
    Condition,
    FieldSpec,
    GroupSpec,
    IdentitySummary,
    LinkSpec,
    ModelOption,
    OptionSpec,
    ProjectConfig,
)
from .settings import VERSION
from .themes import THEME_BY_ID, THEMES

COMPONENT_ORDER = ["scm", "auth", "ui", "data", "quality", "ship", "integrations", "dns", "logs", "docs", "env"]


def opts(choices: list[o.Opt], exclusive: frozenset[str] = frozenset()) -> list[OptionSpec]:
    return [OptionSpec(id=c.id, label=c.label, description=c.description, exclusive=c.id in exclusive) for c in choices]


def when(key: str, equals: Any = None, contains: str | None = None, one_of: list[str] | None = None) -> Condition:
    return Condition(key=key, equals=equals, contains=contains, one_of=one_of)


def any_of(*conditions: Condition) -> Condition:
    return Condition(any=list(conditions))


SIGNED_IN = any_of(*(when("auth.providers", contains=p.id) for p in o.AUTH_PROVIDERS if p.id != "none"))
VISUAL_UI = any_of(*(when("ui.surfaces", contains=s) for s in sorted(o.VISUAL_SURFACES)))
HTTP_API = any_of(when("stack.backend", one_of=["python", "node"]), when("stack.frontend", equals="nextjs"), when("ui.surfaces", contains="api"))
HAS_STORE = when("data.store", one_of=list(o.PERSISTENT_STORES))
SERVER_TARGETS = [t.id for t in o.TARGETS if t.id != "app_store"]


def link(label: str, url: str) -> LinkSpec:
    return LinkSpec(label=label, url=url)


def helper(provider: str, label: str) -> LinkSpec:
    return LinkSpec(label=label, kind="oauth_helper", provider=provider)


def field(key: str, label: str, kind: str, **kwargs: Any) -> FieldSpec:
    return FieldSpec(key=key, label=label, kind=kind, **kwargs)


# --- SCM ---------------------------------------------------------------------


def scm_component(ids: IdentitySummary) -> ComponentSpec:
    def provider_group(provider: str, title: str, user: str | None, token_url: str, steps: list[str], env: str) -> GroupSpec:
        fields: list[FieldSpec] = []
        pat_visible: Condition | None = None
        if user:
            fields.append(
                field(
                    "scm.use_saved_identity",
                    f"Use saved identity ({user})",
                    "boolean",
                    description=f"Detected a logged-in {title} CLI session on this Mac. The agent uses it instead of a token.",
                    hint=f"Switch accounts or refresh scopes with `{'gh' if provider == 'github' else 'glab'} auth login` in Terminal.",
                    prefill_source=f"{'gh' if provider == 'github' else 'glab'} auth status",
                )
            )
            pat_visible = when("scm.use_saved_identity", equals=False)
        fields.append(
            field(
                "scm.pat",
                "Personal access token",
                "secret",
                required=True,
                description=f"Token the agent uses to create the repo and push. Saved in the macOS Keychain and written only to the new project's gitignored .env as {env}.",
                hint="Leave the saved identity on to skip this.",
                instructions=steps,
                links=[link("Create token", token_url)],
                env=env,
                visible_when=pat_visible,
            )
        )
        if provider == "gitlab":
            fields.append(
                field(
                    "scm.gitlab_host",
                    "GitLab host",
                    "text",
                    required=True,
                    description="gitlab.com or your self-managed hostname.",
                    placeholder="gitlab.com",
                    env="GITLAB_HOST",
                )
            )
        return GroupSpec(id=provider, title=title, visible_when=when("scm.provider", equals=provider), fields=fields)

    git_line = " / ".join(x for x in [ids.git_name, ids.git_email] if x) or "not configured (git config --global user.name / user.email)"
    return ComponentSpec(
        id="scm",
        label="Repo",
        description="Where the code lives and what checks every change.",
        selection="single",
        groups=[
            GroupSpec(
                id="provider",
                title="Provider",
                fields=[field("scm.provider", "Provider", "select", required=True, description="Single choice.", options=opts(o.SCM_PROVIDERS))],
            ),
            provider_group(
                "github",
                "GitHub",
                ids.github_user,
                "https://github.com/settings/tokens/new?scopes=repo,workflow,write:packages&description=tmp",
                [
                    "Open the link; GitHub prefills the classic-token scopes repo, workflow, and write:packages.",
                    "Set an expiration, click Generate token, and paste it here.",
                    "Or skip the token: run `gh auth login` in Terminal and reopen this modal to use the saved identity.",
                ],
                "GITHUB_TOKEN",
            ),
            provider_group(
                "gitlab",
                "GitLab",
                ids.gitlab_user,
                "https://gitlab.com/-/user_settings/personal_access_tokens?name=tmp&scopes=api,write_repository",
                [
                    "Open the link (replace gitlab.com with your host if self-managed); scopes api and write_repository are prefilled.",
                    "Set an expiry date, click Create token, and paste it here.",
                    "Or run `glab auth login` in Terminal and reopen this modal to use the saved identity.",
                ],
                "GITLAB_TOKEN",
            ),
            GroupSpec(
                id="repository",
                title="Repository",
                visible_when=when("scm.provider", one_of=["github", "gitlab"]),
                fields=[
                    field("scm.repo_visibility", "Visibility", "select", required=True, description="Who can see the repo.", options=opts(o.REPO_VISIBILITY)),
                    field(
                        "scm.org_or_namespace",
                        "Organization or namespace",
                        "text",
                        description="Create the repo under this org or group instead of your personal account.",
                        placeholder="my-org",
                    ),
                    field(
                        "scm.ci",
                        "CI pipeline",
                        "boolean",
                        description="GitHub Actions on GitHub, .gitlab-ci.yml on GitLab. Runs the QA checks on every push and pull or merge request.",
                        hint="Pick the checks in QA.",
                    ),
                ],
            ),
            GroupSpec(
                id="local",
                title="Local repository",
                description=f"No remote and no token. Commits use your git identity: {git_line}.",
                visible_when=when("scm.provider", equals="local"),
            ),
        ],
    )


# --- Auth --------------------------------------------------------------------


def auth_component(ids: IdentitySummary) -> ComponentSpec:
    def redirect(provider: str, example: str, required: bool = True) -> FieldSpec:
        return field(
            f"auth.{provider}.redirect_uri",
            "Redirect URI",
            "text",
            required=required,
            description="Callback URL of the app you're building. Register the exact same value with the provider.",
            placeholder=example,
            env=f"{provider.upper()}_REDIRECT_URI",
        )

    def refresh(provider: str) -> FieldSpec:
        return field(
            f"auth.{provider}.refresh_token",
            "Refresh token",
            "secret",
            description="Optional. Minted by the local sign-in helper so the agent can test API calls as you.",
            hint="Use the last numbered step above after saving the client ID and secret.",
            env=f"{provider.upper()}_REFRESH_TOKEN",
        )

    apple_hint = f"Detected signing teams: {', '.join(ids.apple_team_ids)}" if ids.apple_team_ids else "Developer account → Membership details."
    return ComponentSpec(
        id="auth",
        label="Persona",
        description="How users sign in and what each kind of user may do.",
        selection="multiple",
        groups=[
            GroupSpec(
                id="providers",
                title="Providers",
                fields=[
                    field(
                        "auth.providers",
                        "Sign-in providers",
                        "multiselect",
                        required=True,
                        description="Multiple choice. 'None' is exclusive and clears the others.",
                        options=opts(o.AUTH_PROVIDERS, frozenset({"none"})),
                    )
                ],
            ),
            GroupSpec(
                id="local",
                title="Local accounts",
                description="Email + password stored by the app. No external integration needed.",
                visible_when=when("auth.providers", contains="local"),
                fields=[
                    field("auth.local.session_strategy", "Session strategy", "select", required=True, description="How signed-in state is kept.", options=opts(o.SESSION_STRATEGIES)),
                    field("auth.local.password_hash", "Password hashing", "select", required=True, description="Algorithm for stored passwords.", options=opts(o.PASSWORD_HASHES)),
                    field("auth.local.mfa", "Require TOTP MFA", "boolean", description="Adds authenticator-app codes at sign-in.", hint="Uses pyotp/otplib; users scan a QR code once."),
                    field("auth.local.session_ttl_hours", "Session lifetime (hours)", "number", required=True, description="How long a session stays valid without activity.", placeholder="24"),
                ],
            ),
            GroupSpec(
                id="google",
                title="Google",
                description="Follow the three numbered steps. Paste the Client ID and secret below, then test sign-in on this Mac.",
                instructions=[
                    "Set up the consent screen: app name, support email, External audience, and add yourself as a test user.",
                    "Create a Web application client. Add your app callback and the helper callback, then copy the Client ID and secret here.",
                    "After the ID and secret are saved, test Google sign-in on this Mac. This step is optional.",
                ],
                links=[
                    link("Set up Google consent screen", "https://console.cloud.google.com/auth/overview"),
                    link("Create Google client ID", "https://console.cloud.google.com/apis/credentials"),
                    helper("google", "Test Google sign-in on this Mac"),
                ],
                visible_when=when("auth.providers", contains="google"),
                fields=[
                    field("auth.google.client_id", "Client ID", "text", required=True, description="Ends in .apps.googleusercontent.com.", env="GOOGLE_CLIENT_ID"),
                    field("auth.google.client_secret", "Client secret", "secret", required=True, description="Starts with GOCSPX-. Saved in the Keychain.", env="GOOGLE_CLIENT_SECRET"),
                    redirect("google", "https://app.example.com/auth/google/callback"),
                    field("auth.google.scopes", "Scopes", "text", description="Space-separated.", placeholder="openid email profile", env="GOOGLE_SCOPES"),
                    refresh("google"),
                ],
            ),
            GroupSpec(
                id="microsoft",
                title="Microsoft (Entra ID)",
                description="App registration in Microsoft Entra. Works for work, school, and personal Microsoft accounts depending on tenant.",
                instructions=[
                    "Entra admin center → App registrations → New registration.",
                    "Supported account types: pick who can sign in; Redirect URI platform Web with your callback.",
                    "Overview: copy Application (client) ID and Directory (tenant) ID.",
                    "Certificates & secrets → New client secret → copy the Value (shown once).",
                ],
                links=[
                    link("Entra app registrations", "https://entra.microsoft.com/#view/Microsoft_AAD_RegisteredApps/ApplicationsListBlade"),
                    helper("microsoft", "Test Microsoft sign-in on this Mac"),
                ],
                visible_when=when("auth.providers", contains="microsoft"),
                fields=[
                    field("auth.microsoft.client_id", "Application (client) ID", "text", required=True, description="GUID from the app's Overview page.", env="AZURE_CLIENT_ID"),
                    field("auth.microsoft.tenant_id", "Directory (tenant) ID", "text", required=True, description="GUID, or common / organizations / consumers.", placeholder="common", env="AZURE_TENANT_ID"),
                    field("auth.microsoft.client_secret", "Client secret value", "secret", required=True, description="The secret Value (not the Secret ID).", env="AZURE_CLIENT_SECRET"),
                    redirect("microsoft", "https://app.example.com/auth/microsoft/callback"),
                    field("auth.microsoft.scopes", "Scopes", "text", description="Include offline_access for refresh tokens.", env="AZURE_SCOPES"),
                    refresh("microsoft"),
                ],
            ),
            GroupSpec(
                id="webex",
                title="Webex",
                description="Webex Integration (OAuth 2.0). The local helper completes the code exchange and saves a refresh token automatically.",
                instructions=[
                    "developer.webex.com → My Webex Apps → Create a New App → Integration.",
                    "Redirect URI(s): your app's callback plus the local helper callback.",
                    "Select scopes (spark:kms and spark:people_read are enough for sign-in).",
                    "Save, then copy Client ID and Client Secret here.",
                ],
                links=[
                    link("Create Webex integration", "https://developer.webex.com/my-apps/new/integration"),
                    helper("webex", "Test Webex sign-in on this Mac"),
                ],
                visible_when=when("auth.providers", contains="webex"),
                fields=[
                    field("auth.webex.client_id", "Client ID", "text", required=True, description="From the integration page.", env="WEBEX_CLIENT_ID"),
                    field("auth.webex.client_secret", "Client secret", "secret", required=True, description="From the integration page.", env="WEBEX_CLIENT_SECRET"),
                    field("auth.webex.scopes", "Scopes", "text", required=True, description="Must match the scopes selected on the integration.", env="WEBEX_SCOPES"),
                    redirect("webex", "https://app.example.com/auth/webex/callback"),
                    field("auth.webex.bot_token", "Bot token", "secret", description="Optional. For apps that also message users as a bot.", links=[link("Create a bot", "https://developer.webex.com/my-apps/new/bot")], env="WEBEX_BOT_TOKEN"),
                    refresh("webex"),
                ],
            ),
            GroupSpec(
                id="apple",
                title="Sign in with Apple",
                description="Needs a paid Apple Developer account and an HTTPS redirect on a real domain; Apple rejects localhost, so there is no local test helper.",
                instructions=[
                    "Identifiers → App ID: enable Sign in with Apple.",
                    "Identifiers → Services IDs → new Services ID (this is the client_id); configure web domain and return URL.",
                    "Keys → new key with Sign in with Apple → download the .p8 once and note the Key ID.",
                    "The app signs a short-lived ES256 JWT with the .p8 key as its client_secret.",
                ],
                links=[link("Certificates, Identifiers & Profiles", "https://developer.apple.com/account/resources/identifiers/list/serviceId")],
                visible_when=when("auth.providers", contains="apple"),
                fields=[
                    field("auth.apple.service_id", "Services ID", "text", required=True, description="Reverse-DNS client_id, e.g. com.example.web.", env="APPLE_SERVICE_ID"),
                    field("auth.apple.team_id", "Team ID", "text", required=True, description="10-character team identifier.", hint=apple_hint, env="APPLE_TEAM_ID"),
                    field("auth.apple.key_id", "Key ID", "text", required=True, description="10-character ID of the Sign in with Apple key.", env="APPLE_KEY_ID"),
                    field("auth.apple.private_key", "Private key (.p8)", "secret", required=True, description="Paste the full -----BEGIN PRIVATE KEY----- block.", env="APPLE_PRIVATE_KEY"),
                    redirect("apple", "https://app.example.com/auth/apple/callback"),
                ],
            ),
            personas_group(),
        ],
    )


# --- UI ----------------------------------------------------------------------


def ui_component() -> ComponentSpec:
    theme_options = [OptionSpec(id=t.id, label=t.label, description=t.summary, details=t.markdown(), preview=t.preview) for t in THEMES]
    return ComponentSpec(
        id="ui",
        label="UI",
        description="Where people use the app and how it looks.",
        selection="settings",
        groups=[
            GroupSpec(
                id="surfaces",
                title="Surfaces",
                description="Accessible labels, full keyboard use, and readable contrast are always part of the prompt.",
                fields=[
                    field(
                        "ui.surfaces",
                        "Surfaces",
                        "multiselect",
                        required=True,
                        description="Multiple choice. 'API only' is exclusive and clears the others.",
                        options=opts(o.SURFACES, frozenset({"api"})),
                    ),
                    field("ui.locale", "Language", "select", description="Pick externalized strings now if a second language is ever likely.", options=opts(o.LOCALES)),
                ],
            ),
            GroupSpec(
                id="theme",
                title="Theme",
                description="Each theme carries written design rules for palette, typography, layout, shapes and shadows, and motion. They go into the prompt verbatim.",
                visible_when=VISUAL_UI,
                fields=[
                    field("ui.theme", "Theme", "select", required=True, description="Single choice. The sample screen shows the selected theme.", options=theme_options, accent_from="ui.accent_override"),
                    field("ui.density", "Density", "select", description="Spacing scale applied on top of the theme.", options=opts(o.DENSITY)),
                    field(
                        "ui.accent_override",
                        "Accent override",
                        "color",
                        description="Replaces the theme accent on buttons, links, and selection. Pick a swatch, type a hex, or open the color wheel.",
                        hint="Theme default keeps the accent from the theme guide.",
                        placeholder="#RRGGBB",
                        options=opts(o.ACCENT_SWATCHES),
                    ),
                ],
            )
        ],
    )


# --- Target ------------------------------------------------------------------


def target_component(ids: IdentitySummary) -> ComponentSpec:
    region_choices = list(o.AWS_REGIONS)
    if ids.aws_default_region and ids.aws_default_region not in o.ids(region_choices):
        region_choices.insert(0, o.Opt(ids.aws_default_region, ids.aws_default_region, "From ~/.aws/config"))

    if ids.aws_profiles:
        profile_field = field(
            "target.aws.profile",
            "AWS profile",
            "select",
            required=True,
            description="Profile the agent passes as --profile / AWS_PROFILE.",
            options=[OptionSpec(id=p, label=p) for p in ids.aws_profiles],
            prefill_source="~/.aws/config",
            env="AWS_PROFILE",
        )
    else:
        profile_field = field(
            "target.aws.profile",
            "AWS profile",
            "text",
            required=True,
            description="No profiles found in ~/.aws. Create one, then reopen this modal.",
            instructions=["SSO: run `aws configure sso`.", "Access keys: run `aws configure` with keys from IAM → Security credentials."],
            env="AWS_PROFILE",
        )

    vercel_note = "Vercel CLI login detected; a token is optional." if ids.vercel_cli_linked else "No Vercel CLI login found."
    if "vercel" in [s.lower() for s in ids.cursor_mcp_servers]:
        vercel_note += " Vercel MCP server is configured in Cursor."

    groups = [
        GroupSpec(
            id="kind",
            title="Deploy target",
            fields=[field("target.kind", "Target", "select", required=True, description="Single choice.", options=opts(o.TARGETS))],
        ),
        GroupSpec(
            id="local",
            title="Local",
            visible_when=when("target.kind", equals="local"),
            fields=[
                field("target.local.runtime", "Runtime", "select", required=True, description="Command used to run the app.", options=opts(o.LOCAL_RUNTIMES)),
                field("target.local.port", "Port", "number", required=True, description="Local HTTP port.", placeholder="8000", env="PORT"),
                field("target.local.hot_reload", "Hot reload", "boolean", description="Restart on file changes during development.", hint="uvicorn --reload, next dev, or swift run with a file watcher."),
            ],
        ),
        GroupSpec(
            id="vercel",
            title="Vercel",
            description=vercel_note,
            instructions=["Run `vercel login` once in Terminal (opens a browser to approve).", "Run `vercel link` in the project to create .vercel/project.json with org and project IDs."],
            links=[link("Vercel tokens", "https://vercel.com/account/tokens"), link("Vercel login docs", "https://vercel.com/docs/cli/login")],
            visible_when=when("target.kind", equals="vercel"),
            fields=[
                field("target.vercel.framework", "Framework preset", "select", required=True, description="Sets build and output settings.", options=opts(o.VERCEL_FRAMEWORKS)),
                field(
                    "target.vercel.token",
                    "Vercel token",
                    "secret",
                    required=not ids.vercel_cli_linked,
                    description="For CI and non-interactive deploys.",
                    instructions=["Account Settings → Tokens → Create, scope to your team, set expiration."],
                    links=[link("Create token", "https://vercel.com/account/tokens")],
                    prefill_source="Vercel CLI auth" if ids.vercel_cli_linked else None,
                    env="VERCEL_TOKEN",
                ),
                field("target.vercel.org_id", "Org / team ID", "text", description="team_… from .vercel/project.json or Team Settings.", env="VERCEL_ORG_ID"),
                field("target.vercel.project_id", "Project ID", "text", description="prj_… from .vercel/project.json; created by `vercel link` if empty.", env="VERCEL_PROJECT_ID"),
                field("target.vercel.region", "Function region", "select", description="Put functions next to the database.", options=opts(o.VERCEL_REGIONS)),
                field("target.vercel.storage", "Storage integration", "select", description="Marketplace storage to provision.", options=opts(o.VERCEL_STORAGE)),
            ],
        ),
        GroupSpec(
            id="aws",
            title="AWS",
            instructions=["Prefer SSO profiles (`aws configure sso`) over long-lived keys.", "The agent verifies access with `aws sts get-caller-identity --profile <profile>`."],
            links=[link("AWS access portal", "https://console.aws.amazon.com/"), link("IAM security credentials", "https://console.aws.amazon.com/iam/home#/security_credentials")],
            visible_when=when("target.kind", equals="aws"),
            fields=[
                profile_field,
                field("target.aws.region", "Region", "select", required=True, description="Region for every resource.", options=opts(region_choices), prefill_source="~/.aws/config" if ids.aws_default_region else None, env="AWS_REGION"),
                field("target.aws.compute", "Compute", "select", required=True, description="Service that runs the app.", options=opts(o.AWS_COMPUTE)),
                field("target.aws.instance_type", "Instance type", "select", description="EC2 size.", options=opts(o.AWS_INSTANCE_TYPES), visible_when=when("target.aws.compute", equals="ec2_free_tier")),
                field("target.aws.ingress_ports", "Public ports", "text", description="Comma-separated ports open to 0.0.0.0/0 in the security group.", placeholder="22,80,443"),
                field("target.aws.access_key_id", "Access key ID", "text", description="Only if you don't use a profile.", env="AWS_ACCESS_KEY_ID"),
                field("target.aws.secret_access_key", "Secret access key", "secret", description="Only if you don't use a profile.", env="AWS_SECRET_ACCESS_KEY"),
            ],
        ),
        GroupSpec(
            id="app_store",
            title="App Store",
            instructions=[
                "Register the bundle ID under Certificates, Identifiers & Profiles.",
                "App Store Connect → Users and Access → Integrations → App Store Connect API: create a key (App Manager), download the .p8, note Key ID and Issuer ID.",
                "Publish privacy policy, terms, and account-deletion pages before submission.",
            ],
            links=[link("App Store Connect API keys", "https://appstoreconnect.apple.com/access/integrations/api"), link("Developer account", "https://developer.apple.com/account")],
            visible_when=when("target.kind", equals="app_store"),
            fields=[
                field("target.app_store.platform", "Platform", "select", required=True, description="Which Apple platforms to ship.", options=opts(o.APP_PLATFORMS)),
                field("target.app_store.bundle_id", "Bundle ID", "text", required=True, description="Reverse-DNS identifier.", placeholder="com.example.app", env="APP_BUNDLE_ID"),
                field(
                    "target.app_store.team_id",
                    "Team ID",
                    "text",
                    required=True,
                    description="10-character Apple Developer team ID.",
                    hint=f"Detected: {', '.join(ids.apple_team_ids)}" if ids.apple_team_ids else "Developer account → Membership details.",
                    prefill_source="security find-identity" if ids.apple_team_ids else None,
                    env="APPLE_TEAM_ID",
                ),
                field("target.app_store.distribution", "Distribution", "select", required=True, description="How builds reach users.", options=opts(o.APP_DISTRIBUTION)),
                field("target.app_store.asc_key_id", "ASC API key ID", "text", description="For automated uploads with xcrun altool / notarytool.", env="ASC_KEY_ID"),
                field("target.app_store.asc_issuer_id", "ASC issuer ID", "text", description="UUID shown above the keys table.", env="ASC_ISSUER_ID"),
                field("target.app_store.asc_private_key", "ASC private key (.p8)", "secret", description="Paste the .p8 contents.", env="ASC_PRIVATE_KEY"),
                field("target.app_store.privacy_policy_url", "Privacy policy URL", "text", required=True, description="Required by App Review.", placeholder="https://example.com/privacy"),
                field("target.app_store.terms_url", "Terms URL", "text", required=True, description="Terms and conditions page.", placeholder="https://example.com/terms"),
                field("target.app_store.data_deletion_url", "Account deletion URL", "text", required=True, description="Apps with accounts must offer in-app deletion and a web page.", placeholder="https://example.com/delete-account"),
            ],
        ),
        GroupSpec(
            id="systemd",
            title="Systemd",
            instructions=["The agent writes a .service unit, copies it with scp, then runs systemctl daemon-reload and enable --now.", "SSH access uses keys from ~/.ssh."],
            visible_when=when("target.kind", equals="systemd"),
            fields=[
                field("target.systemd.host", "Host", "text", required=True, description="localhost or user@host for SSH.", placeholder="ubuntu@203.0.113.10", env="DEPLOY_HOST"),
                field("target.systemd.unit_type", "Unit type", "select", required=True, description="System-wide or per-user unit.", options=opts(o.SYSTEMD_UNIT_TYPES)),
                field("target.systemd.service_user", "Service user", "text", required=True, description="Account the process runs as.", placeholder="app"),
                field("target.systemd.working_directory", "Working directory", "text", required=True, description="Absolute path on the host.", placeholder="/opt/app"),
                field("target.systemd.restart", "Restart policy", "select", required=True, description="Restart= in the unit.", options=opts(o.SYSTEMD_RESTART)),
                field("target.systemd.hardening", "Hardening", "select", description="Sandboxing directives.", options=opts(o.SYSTEMD_HARDENING)),
            ],
        ),
        GroupSpec(
            id="container",
            title="Container",
            description=f"Detected runtimes: {', '.join(ids.container_runtimes) or 'none'}.",
            links=[link("GitHub packages token", "https://github.com/settings/tokens/new?scopes=write:packages&description=tmp-registry")],
            visible_when=when("target.kind", equals="container"),
            fields=[
                field("target.container.runtime", "Runtime", "select", required=True, description="Where the container runs.", options=opts(o.CONTAINER_RUNTIMES)),
                field("target.container.base_image", "Base image", "select", required=True, description="FROM image family.", options=opts(o.CONTAINER_BASE_IMAGES)),
                field("target.container.registry", "Registry", "select", required=True, description="Where images are pushed.", options=opts(o.CONTAINER_REGISTRIES)),
                field("target.container.expose_port", "Exposed port", "number", required=True, description="EXPOSE and published port.", placeholder="8000"),
                field("target.container.registry_username", "Registry username", "text", description="Login for docker login.", env="REGISTRY_USERNAME"),
                field("target.container.registry_token", "Registry token", "secret", description="Password or token for the registry.", env="REGISTRY_TOKEN"),
                field("target.container.multi_arch", "Architectures", "select", description="Platforms to build.", options=opts(o.MULTI_ARCH)),
            ],
        ),
        GroupSpec(
            id="health",
            title="Health and tracing",
            description="How you can tell the running app is alive and where time goes.",
            fields=[
                field(
                    "target.health_check",
                    "Health endpoint",
                    "boolean",
                    description="GET /health returns 200 with the version and checks the database; deploys and containers probe it.",
                    visible_when=when("target.kind", one_of=SERVER_TARGETS),
                ),
                field("logs.traces", "Traces and metrics", "boolean", description="OpenTelemetry auto-instrumentation exported over OTLP.", hint="Reads OTEL_EXPORTER_OTLP_ENDPOINT."),
            ],
        ),
    ]
    return ComponentSpec(id="target", label="Runtime", description="Where the app runs and how you can tell it is healthy.", selection="settings", groups=groups)


def ship_component(ids: IdentitySummary) -> ComponentSpec:
    stack = stack_component()
    target = target_component(ids)
    return ComponentSpec(
        id="ship",
        label="Ship",
        description="Languages, frameworks, where the app runs, and how you can tell it is healthy.",
        selection="settings",
        groups=[*stack.groups, *target.groups],
    )


# --- Personas, Build, Data, Logs, Quality, Docs ------------------------------


def personas_group() -> GroupSpec:
    return GroupSpec(
        id="personas",
        title="User personas",
        description="Each persona becomes a role the agent enforces on every API route and reflects in the UI.",
        visible_when=SIGNED_IN,
        fields=[
            field(
                "personas.presets",
                "Common personas",
                "multiselect",
                description="Multiple choice. Each comes with a default set of permissions.",
                hint="Pick none for a single-user app.",
                options=opts(o.PERSONAS),
            ),
            field(
                "personas.custom",
                "Custom personas",
                "list",
                description="One per line, as Name: what they can do.",
                hint="Example: Coach: sees every athlete on their team, edits training plans.",
                placeholder="Name: what they can do",
            ),
            field(
                "personas.default_persona",
                "Default for new sign-ups",
                "select",
                description="Persona assigned to new accounts, chosen from the common personas selected above.",
                hint="The first account to sign up becomes Owner when Owner is selected.",
                options=opts(o.PERSONAS),
                options_from="personas.presets",
            ),
            field(
                "personas.authorization",
                "Assignment model",
                "select",
                description="How personas attach to accounts.",
                options=opts(o.AUTHZ_MODELS),
            ),
        ],
    )


def aws_profile_field(key: str, label: str, description: str, ids: IdentitySummary, **kwargs: Any) -> FieldSpec:
    if ids.aws_profiles:
        return field(key, label, "select", description=description, options=[OptionSpec(id=p, label=p) for p in ids.aws_profiles], prefill_source="~/.aws/config", env="AWS_PROFILE", **kwargs)
    return field(key, label, "text", description=f"{description} No profiles found in ~/.aws; run `aws configure sso`, then reopen this modal.", placeholder="default", env="AWS_PROFILE", **kwargs)


def stack_component() -> ComponentSpec:
    return ComponentSpec(
        id="stack",
        label="Build",
        description="Languages and frameworks.",
        selection="settings",
        groups=[
            GroupSpec(
                id="languages",
                title="Languages and frameworks",
                fields=[
                    field("stack.backend", "Backend", "select", required=True, description="Server code, if the app has any.", options=opts(o.BACKENDS)),
                    field("stack.frontend", "Frontend", "select", required=True, description="Client the user sees.", options=opts(o.FRONTENDS)),
                    field("stack.styling", "Styling", "select", description="How the web frontend applies the theme.", options=opts(o.STYLING), visible_when=when("stack.frontend", one_of=list(o.WEB_FRONTENDS))),
                ],
            ),
        ],
    )


def integrations_component(ids: IdentitySummary) -> ComponentSpec:
    return ComponentSpec(
        id="integrations",
        label="Integrations",
        description="Stripe, email, and other features that are painful to bolt on later.",
        selection="settings",
        groups=[
            GroupSpec(
                id="integrations",
                title="Integrations",
                description="Features that are painful to bolt on later. Each adds its own section to the prompt.",
                fields=[field("stack.integrations", "Integrations", "multiselect", description="Multiple choice.", options=opts(o.INTEGRATIONS))],
            ),
            GroupSpec(
                id="stripe",
                title="Stripe",
                links=[link("Stripe API keys", "https://dashboard.stripe.com/test/apikeys")],
                visible_when=when("stack.integrations", contains="stripe"),
                fields=[
                    field("stack.stripe_secret_key", "Secret key", "secret", description="Starts with sk_test_ while building. Saved in the Keychain.", hint="Developers → API keys.", env="STRIPE_SECRET_KEY"),
                ],
            ),
            GroupSpec(
                id="email",
                title="Email",
                description="Amazon SES by default: the agent creates the sender identity with your local AWS profile. Pick Resend to use a hosted API key instead.",
                links=[link("Amazon SES console", "https://console.aws.amazon.com/ses/"), link("Resend API keys", "https://resend.com/api-keys")],
                visible_when=when("stack.integrations", contains="email"),
                fields=[
                    field("stack.email_provider", "Provider", "select", required=True, description="Who sends the mail.", options=opts(o.EMAIL_PROVIDERS)),
                    aws_profile_field("stack.email_aws_profile", "AWS profile", "Profile used to create and verify the SES sender; also what local runs send with.", ids, visible_when=when("stack.email_provider", equals="ses")),
                    field("stack.email_aws_region", "SES region", "text", description="Blank uses the profile's region.", placeholder="us-east-1", env="AWS_REGION", visible_when=when("stack.email_provider", equals="ses")),
                    field("stack.email_from", "From address", "text", description="Sender identity to create. With a domain in DNS, no-reply@<domain> is used when blank.", placeholder="no-reply@example.com"),
                    field("stack.email_api_key", "Email API key", "secret", description="Sending key for Resend. Saved in the Keychain.", env="EMAIL_API_KEY", visible_when=when("stack.email_provider", equals="resend")),
                ],
            ),
        ],
    )


def dns_component(ids: IdentitySummary) -> ComponentSpec:
    return ComponentSpec(
        id="dns",
        label="DNS",
        description="Custom domain and the DNS records that point it at the app.",
        selection="settings",
        groups=[
            GroupSpec(
                id="domain",
                title="Domain",
                description="Point a custom domain at the Vercel app once it is deployed.",
                links=[link("Vercel domains", "https://vercel.com/dashboard/domains"), link("Route 53 hosted zones", "https://console.aws.amazon.com/route53/v2/hostedzones")],
                visible_when=when("target.kind", equals="vercel"),
                fields=[
                    field("stack.domain_source", "Domain from", "select", description="Where the domain's DNS lives.", options=opts(o.DOMAIN_SOURCES)),
                    field("stack.domain_name", "Domain", "text", required=True, description="Apex or subdomain to serve the app on.", placeholder="app.example.com", visible_when=when("stack.domain_source", one_of=["vercel", "route53"])),
                    aws_profile_field("stack.domain_aws_profile", "AWS profile", "Profile that can edit the Route 53 hosted zone.", ids, visible_when=when("stack.domain_source", equals="route53")),
                ],
            ),
            GroupSpec(
                id="aws_domain",
                title="AWS domain",
                description="Optional Route 53 hosted zone for a friendly URL and TLS on the AWS target.",
                links=[link("Route 53 hosted zones", "https://console.aws.amazon.com/route53/v2/hostedzones")],
                visible_when=when("target.kind", equals="aws"),
                fields=[
                    field("target.aws.domain", "Route 53 domain", "text", description="Optional hosted zone for a friendly URL and TLS.", placeholder="app.example.com"),
                ],
            ),
            GroupSpec(
                id="no_public_dns",
                title="No public DNS",
                description="Custom domains apply when Ship is Vercel or AWS. Pick one of those targets to set DNS here.",
                visible_when=when("target.kind", one_of=["local", "app_store", "systemd", "container"]),
            ),
        ],
    )


def data_component() -> ComponentSpec:
    return ComponentSpec(
        id="data",
        label="Data",
        description="Where state lives. Hard to change after the first migration.",
        selection="settings",
        groups=[
            GroupSpec(
                id="store",
                title="Store",
                description="Every schema change ships as a migration. SQL migration files are run by you unless the target is Vercel with Supabase or Neon.",
                fields=[
                    field("data.store", "Primary store", "select", required=True, description="Single choice.", options=opts(o.DATA_STORES)),
                    field("data.access", "Data access", "select", description="How code talks to the store.", options=opts(o.DATA_ACCESS), visible_when=HAS_STORE),
                    field("data.tenancy", "Tenancy", "select", description="How data is partitioned between customers.", hint="Pairs with 'Personas per workspace' in Persona.", options=opts(o.TENANCY), visible_when=HAS_STORE),
                    field("data.seed", "Dev seed script", "boolean", description="A script that fills a fresh database with realistic sample data.", visible_when=HAS_STORE),
                    field("data.cache", "Cache", "select", description="Optional cache and queue backend.", options=opts(o.CACHES)),
                ],
            )
        ],
    )


def logs_component() -> ComponentSpec:
    return ComponentSpec(
        id="logs",
        label="Logs",
        description="Where the running app writes logs, and how those files roll over.",
        selection="settings",
        groups=logs_groups(),
    )


def logs_groups() -> list[GroupSpec]:
    def common(dest: str, default_format: bool = True) -> list[FieldSpec]:
        fields = [field(f"logs.{dest}.level", "Level", "select", required=True, description="Minimum level for this destination.", options=opts(o.LOG_LEVELS))]
        if default_format:
            fields.append(field(f"logs.{dest}.format", "Format", "select", required=True, description="logging.Formatter used by this handler.", options=opts(o.LOG_FORMATS)))
        return fields

    return [
        GroupSpec(
            id="log_destinations",
            title="Logs",
            description="Each destination becomes a logging handler on the root logger. Slow handlers (REST, database) sit behind QueueHandler + QueueListener so requests never block.",
            links=[link("logging.handlers reference", "https://docs.python.org/3/library/logging.handlers.html"), link("Logging cookbook", "https://docs.python.org/3/howto/logging-cookbook.html")],
            fields=[field("logs.destinations", "Destinations", "multiselect", required=True, description="Multiple choice.", options=opts(o.LOG_DESTINATIONS))],
        ),
        GroupSpec(
            id="log_file",
            title="Log to file",
            visible_when=when("logs.destinations", contains="file"),
            fields=[
                field("logs.file.path", "Path", "text", required=True, description="Relative to the app's working directory.", placeholder="logs/app.log"),
                field("logs.file.rotation_mode", "Rotation", "select", required=True, description="How files roll over.", options=opts(o.ROTATION_MODES)),
                field("logs.file.max_bytes", "Max size (bytes)", "number", required=True, description="RotatingFileHandler maxBytes.", hint="1048576 = 1 MB.", visible_when=when("logs.file.rotation_mode", equals="size")),
                field("logs.file.when", "Interval", "select", required=True, description="TimedRotatingFileHandler when.", options=opts(o.ROTATION_WHEN), visible_when=when("logs.file.rotation_mode", equals="timed")),
                field("logs.file.backup_count", "Copies kept", "number", required=True, description="backupCount; oldest files are deleted.", hint="3 keeps app.log.1 … app.log.3."),
                *common("file"),
            ],
        ),
        GroupSpec(id="log_stdout", title="Log to stdout", visible_when=when("logs.destinations", contains="stdout"), fields=common("stdout")),
        GroupSpec(
            id="log_syslog",
            title="Log to syslog",
            visible_when=when("logs.destinations", contains="syslog"),
            fields=[
                field("logs.syslog.address", "Address", "text", required=True, description="host:port or a socket path.", hint="macOS local: /var/run/syslog · Linux local: /dev/log", placeholder="localhost:514"),
                field("logs.syslog.socktype", "Transport", "select", required=True, description="SysLogHandler socktype.", options=opts(o.SYSLOG_SOCKTYPES)),
                *common("syslog"),
            ],
        ),
        GroupSpec(
            id="log_rest_api",
            title="Log to REST API",
            visible_when=when("logs.destinations", contains="rest_api"),
            fields=[
                field("logs.rest_api.endpoint", "Endpoint URL", "text", required=True, description="HTTPS endpoint that accepts JSON log batches.", placeholder="https://logs.example.com/ingest", env="LOG_ENDPOINT"),
                field("logs.rest_api.api_token", "API token", "secret", description="Sent as Authorization: Bearer.", hint="From the log collector's settings.", env="LOG_API_TOKEN"),
                *common("rest_api"),
            ],
        ),
        GroupSpec(
            id="log_database",
            title="Log to database",
            visible_when=when("logs.destinations", contains="database"),
            fields=[
                field("logs.database.engine", "Engine", "select", required=True, description="Where the log table lives.", options=opts(o.DB_LOG_ENGINES)),
                field("logs.database.table", "Table", "text", required=True, description="Columns: ts, level, logger, file, line, func, message, extra JSON.", placeholder="app_logs"),
                field("logs.database.retention_days", "Retention (days)", "number", required=True, description="A daily job deletes older rows.", placeholder="30"),
                *common("database", default_format=False),
            ],
        ),
    ]


def quality_component() -> ComponentSpec:
    return ComponentSpec(
        id="quality",
        label="QA",
        description="Checks every change must pass, locally and in CI.",
        selection="settings",
        groups=[
            GroupSpec(
                id="checks",
                title="Checks",
                description="New behavior ships with a test. CI runs every check below when Repo has CI on.",
                fields=[
                    field("quality.unit", "Unit tests", "select", required=True, description="Framework for unit and API tests.", options=opts(o.UNIT_TESTS)),
                    field("quality.browser", "Browser tests", "select", description="End-to-end tests for the web surface.", options=opts(o.BROWSER_TESTS), visible_when=when("ui.surfaces", contains="web")),
                    field("quality.lint", "Lint and format", "select", required=True, description="Style gate that fails CI.", options=opts(o.LINTERS)),
                    field("quality.typecheck", "Type check", "boolean", description="mypy for Python and tsc --noEmit for TypeScript."),
                    field("quality.coverage_percent", "Coverage gate (%)", "number", description="Minimum line coverage CI enforces.", hint="Empty = no gate. 80 is a common bar.", placeholder="off"),
                ],
            )
        ],
    )


def env_component() -> ComponentSpec:
    return ComponentSpec(
        id="env",
        label="Env",
        description="Project environment variables written to the launched .env. Mark a row secret to keep the value in the Keychain.",
        selection="settings",
        groups=[
            GroupSpec(
                id="vars",
                title="Variables",
                description="Names must be valid environment identifiers. Secret values stay masked until you click the eye.",
                fields=[
                    field(
                        "env.vars",
                        "Environment variables",
                        "envlist",
                        description="Each row is written to .env on Launch. Secret rows never appear in the prompt.",
                        hint="Click the eye on a secret row to reveal the stored value.",
                    )
                ],
            )
        ],
    )


def docs_component() -> ComponentSpec:
    return ComponentSpec(
        id="docs",
        label="Artifacts",
        description="Docs, API conventions, license, and releases.",
        selection="settings",
        groups=[
            GroupSpec(
                id="docs",
                title="Documentation",
                fields=[
                    field("docs.files", "Files", "multiselect", required=True, description="Documentation files to create and keep current.", options=opts(o.DOC_FILES)),
                    field("docs.output_formats", "Output formats", "multiselect", required=True, description="How docs are delivered.", options=opts(o.DOC_FORMATS)),
                    field("docs.diagram_language", "Diagram language", "select", required=True, description="Language for application-flow and architecture diagrams.", options=opts(o.DIAGRAM_LANGUAGES)),
                    field("docs.docs_site", "Docs site", "select", description="Optional generator for a published docs site.", options=opts(o.DOC_SITES)),
                ],
            ),
            GroupSpec(
                id="api",
                title="API conventions",
                description="Applies to every HTTP route the app exposes.",
                visible_when=HTTP_API,
                fields=[
                    field("docs.pagination", "List pagination", "select", description="How list endpoints page through results.", options=opts(o.PAGINATION)),
                    field("docs.api_versioning", "Versioning", "select", description="Path prefix for breaking changes.", options=opts(o.API_VERSIONING)),
                ],
            ),
            GroupSpec(
                id="release",
                title="License and releases",
                fields=[
                    field("docs.license", "License", "select", description="LICENSE file and package metadata.", options=opts(o.LICENSES)),
                    field("docs.releases", "Releases", "select", description="How versions are cut.", options=opts(o.RELEASES)),
                ],
            ),
        ],
    )


# --- Assembly ----------------------------------------------------------------


def build(ids: IdentitySummary, models: list[ModelOption], models_source: str, models_error: str | None) -> CatalogResponse:
    components = {
        "scm": scm_component(ids),
        "auth": auth_component(ids),
        "ui": ui_component(),
        "data": data_component(),
        "quality": quality_component(),
        "ship": ship_component(ids),
        "integrations": integrations_component(ids),
        "dns": dns_component(ids),
        "logs": logs_component(),
        "docs": docs_component(),
        "env": env_component(),
    }
    return CatalogResponse(
        version=VERSION,
        components=[components[c] for c in COMPONENT_ORDER],
        identities=ids,
        models=models,
        models_source=models_source,  # type: ignore[arg-type]
        models_error=models_error,
    )


def all_fields(catalog: CatalogResponse) -> list[tuple[GroupSpec, FieldSpec]]:
    return [(g, f) for c in catalog.components for g in c.groups for f in g.fields]


def get_path(data: dict[str, Any], path: str) -> Any:
    node: Any = data
    for part in path.split("."):
        if not isinstance(node, dict):
            return None
        node = node.get(part)
    return node


def evaluate(condition: Condition | None, data: dict[str, Any]) -> bool:
    if condition is None:
        return True
    if condition.all is not None and not all(evaluate(c, data) for c in condition.all):
        return False
    if condition.any is not None and not any(evaluate(c, data) for c in condition.any):
        return False
    if condition.key is None:
        return True
    value = get_path(data, condition.key)
    if condition.equals is not None and value != condition.equals:
        return False
    if condition.contains is not None and condition.contains not in (value or []):
        return False
    if condition.one_of is not None and value not in condition.one_of:
        return False
    return True


def missing_required(catalog: CatalogResponse, data: dict[str, Any], has_secret: dict[str, bool]) -> list[str]:
    missing: list[str] = []
    for group, spec in all_fields(catalog):
        if not spec.required or not evaluate(group.visible_when, data) or not evaluate(spec.visible_when, data):
            continue
        if spec.kind == "secret":
            if not has_secret.get(spec.key):
                missing.append(spec.key)
            continue
        if get_path(data, spec.key) in (None, "", []):
            missing.append(spec.key)
    if get_path(data, "model.model_id") in (None, "", []):
        missing.append("model.model_id")
    return missing


def summaries(config: ProjectConfig, models: list[ModelOption]) -> dict[str, str]:
    """Short text shown next to each menu button, keyed by component id."""
    model_id = config.model.model_id
    model_name = next((m.display_name for m in models if m.id == model_id), model_id or "none")
    providers = [o.label_of(o.AUTH_PROVIDERS, p) for p in config.auth.providers]
    access = ", ".join(providers) if len(providers) <= 2 else f"{len(providers)} providers"
    persona_count = len(config.personas.presets) + len(config.personas.custom)
    if persona_count and config.auth.providers != ["none"]:
        access += f" · {persona_count} persona{'s' if persona_count > 1 else ''}"
    theme = THEME_BY_ID[config.ui.theme]
    interface = theme.label if config.has_visual_ui() else ", ".join(o.label_of(o.SURFACES, s) for s in config.ui.surfaces)
    build_parts = [o.label_of(choices, v) for choices, v in ((o.BACKENDS, config.stack.backend), (o.FRONTENDS, config.stack.frontend)) if v != "none"]
    data = o.label_of(o.DATA_STORES, config.data.store)
    if config.data.cache != "none":
        data += " + " + o.label_of(o.CACHES, config.data.cache)
    checks = [o.label_of(o.UNIT_TESTS, u) for u in config.unit_frameworks()]
    if config.has_web_ui() and config.quality.browser != "none":
        checks.append(o.label_of(o.BROWSER_TESTS, config.quality.browser))
    return {
        "model": model_name,
        "scm": o.label_of(o.SCM_PROVIDERS, config.scm.provider) + (" + CI" if config.scm.ci and config.scm.provider != "local" else ""),
        "auth": access,
        "ui": interface,
        "data": data,
        "quality": " + ".join(checks) or "none",
        "ship": ((" + ".join(build_parts) or "none") + " · " + o.label_of(o.TARGETS, config.target.kind)),
        "integrations": ", ".join(o.label_of(o.INTEGRATIONS, i) for i in config.stack.integrations) or "none",
        "dns": (config.stack.domain_name or "").strip() or (config.target.aws.domain or "").strip() or "none",
        "logs": ", ".join(o.label_of(o.LOG_DESTINATIONS, d) for d in config.logs.destinations) or "none",
        "docs": f"{len(config.docs.files)} files",
        "env": f"{len(config.env.vars)} vars" if config.env.vars else "none",
    }
