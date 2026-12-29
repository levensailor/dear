"""Pydantic models for project configuration, catalog metadata, and action requests."""

from __future__ import annotations

from typing import Annotated, Any, Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

from . import options as o
from .themes import THEME_OPTIONS, ThemePreview

MASK = "••••••••"
PROJECT_ID_PATTERN = r"^[A-Za-z0-9-]{1,64}$"
SLUG_PATTERN = r"^[a-z0-9][a-z0-9-]{0,62}$"
ENV_NAME_PATTERN = r"^[A-Za-z_][A-Za-z0-9_]{0,127}$"


def lit(choices: list[o.Opt]) -> Any:
    return Literal[o.ids(choices)]  # type: ignore[valid-type]


Secret = Annotated[str | None, Field(default=None, max_length=20_000, json_schema_extra={"secret": True})]
Text = Annotated[str | None, Field(default=None, max_length=2_000)]
Port = Annotated[int, Field(ge=1, le=65_535)]


class Strict(BaseModel):
    model_config = ConfigDict(extra="forbid")

    @model_validator(mode="before")
    @classmethod
    def null_means_default(cls, data: Any) -> Any:
        """A cleared field arrives as null; fields with a non-null default fall back to it."""
        if not isinstance(data, dict):
            return data
        cleaned = dict(data)
        for name, value in data.items():
            spec = cls.model_fields.get(name)
            if value is None and spec is not None and spec.default is not None and not spec.is_required():
                cleaned.pop(name)
        return cleaned


def unique(values: list[str]) -> list[str]:
    if len(values) != len(set(values)):
        raise ValueError("duplicate selections")
    return values


# --- Sections ----------------------------------------------------------------


class ModelParam(Strict):
    id: str
    value: str


class ModelConfig(Strict):
    model_id: str | None = None
    params: list[ModelParam] = []


class ScmConfig(Strict):
    provider: lit(o.SCM_PROVIDERS) = "github"
    use_saved_identity: bool = True
    pat: Secret
    repo_visibility: lit(o.REPO_VISIBILITY) = "private"
    org_or_namespace: Text
    gitlab_host: str = "gitlab.com"
    ci: bool = True


class LocalAuth(Strict):
    session_strategy: lit(o.SESSION_STRATEGIES) = "jwt_cookie"
    password_hash: lit(o.PASSWORD_HASHES) = "argon2id"
    mfa: bool = False
    session_ttl_hours: Annotated[int, Field(ge=1, le=8_760)] = 24


class GoogleAuth(Strict):
    client_id: Text
    client_secret: Secret
    redirect_uri: Text
    scopes: str = "openid email profile"
    refresh_token: Secret


class MicrosoftAuth(Strict):
    client_id: Text
    tenant_id: str = "common"
    client_secret: Secret
    redirect_uri: Text
    scopes: str = "openid profile email offline_access User.Read"
    refresh_token: Secret


class WebexAuth(Strict):
    client_id: Text
    client_secret: Secret
    scopes: str = "spark:kms spark:people_read"
    redirect_uri: Text
    bot_token: Secret
    refresh_token: Secret


class AppleAuth(Strict):
    service_id: Text
    team_id: Text
    key_id: Text
    private_key: Secret
    redirect_uri: Text


class AuthConfig(Strict):
    providers: list[lit(o.AUTH_PROVIDERS)] = ["none"]
    local: LocalAuth = LocalAuth()
    google: GoogleAuth = GoogleAuth()
    microsoft: MicrosoftAuth = MicrosoftAuth()
    webex: WebexAuth = WebexAuth()
    apple: AppleAuth = AppleAuth()

    @field_validator("providers")
    @classmethod
    def exclusive_none(cls, value: list[str]) -> list[str]:
        unique(value)
        if not value:
            return ["none"]
        if "none" in value and len(value) > 1:
            raise ValueError("'none' cannot be combined with other providers")
        return value


class UiConfig(Strict):
    surfaces: list[lit(o.SURFACES)] = ["web"]
    theme: lit(THEME_OPTIONS) = "brutalist"
    density: lit(o.DENSITY) = "compact"
    accent_override: Annotated[str | None, Field(default=None, pattern=r"^#[0-9A-Fa-f]{6}$")]
    locale: lit(o.LOCALES) = "single"

    @field_validator("surfaces")
    @classmethod
    def exclusive_api(cls, value: list[str]) -> list[str]:
        unique(value)
        if not value:
            return ["web"]
        if "api" in value and len(value) > 1:
            raise ValueError("'api' cannot be combined with other surfaces")
        return value


class LocalTarget(Strict):
    runtime: lit(o.LOCAL_RUNTIMES) = "uv"
    port: Port = 8000
    hot_reload: bool = True


class VercelTarget(Strict):
    framework: lit(o.VERCEL_FRAMEWORKS) = "fastapi"
    token: Secret
    org_id: Text
    project_id: Text
    region: lit(o.VERCEL_REGIONS) = "iad1"
    storage: lit(o.VERCEL_STORAGE) = "none"


class AwsTarget(Strict):
    profile: Text
    region: str = "us-east-1"
    compute: lit(o.AWS_COMPUTE) = "ec2_free_tier"
    instance_type: lit(o.AWS_INSTANCE_TYPES) = "t4g.micro"
    ingress_ports: Annotated[str, Field(pattern=r"^\s*\d{1,5}(\s*,\s*\d{1,5})*\s*$")] = "22,80,443"
    domain: Text
    access_key_id: Text
    secret_access_key: Secret


class AppStoreTarget(Strict):
    platform: lit(o.APP_PLATFORMS) = "ios"
    bundle_id: Text
    team_id: Text
    distribution: lit(o.APP_DISTRIBUTION) = "testflight"
    asc_key_id: Text
    asc_issuer_id: Text
    asc_private_key: Secret
    privacy_policy_url: Text
    terms_url: Text
    data_deletion_url: Text


class SystemdTarget(Strict):
    host: str = "localhost"
    unit_type: lit(o.SYSTEMD_UNIT_TYPES) = "system"
    service_user: Text
    working_directory: Text
    restart: lit(o.SYSTEMD_RESTART) = "on-failure"
    hardening: lit(o.SYSTEMD_HARDENING) = "standard"


class ContainerTarget(Strict):
    runtime: lit(o.CONTAINER_RUNTIMES) = "docker"
    base_image: lit(o.CONTAINER_BASE_IMAGES) = "python-slim"
    registry: lit(o.CONTAINER_REGISTRIES) = "ghcr.io"
    expose_port: Port = 8000
    registry_username: Text
    registry_token: Secret
    multi_arch: lit(o.MULTI_ARCH) = "arm64_amd64"


class TargetConfig(Strict):
    kind: lit(o.TARGETS) = "local"
    health_check: bool = True
    local: LocalTarget = LocalTarget()
    vercel: VercelTarget = VercelTarget()
    aws: AwsTarget = AwsTarget()
    app_store: AppStoreTarget = AppStoreTarget()
    systemd: SystemdTarget = SystemdTarget()
    container: ContainerTarget = ContainerTarget()


class PersonasConfig(Strict):
    presets: list[lit(o.PERSONAS)] = []
    custom: list[Annotated[str, Field(min_length=1, max_length=300)]] = Field(default=[], max_length=30)
    default_persona: Annotated[str | None, Field(default=None)]
    authorization: lit(o.AUTHZ_MODELS) = "single_role"

    @field_validator("presets")
    @classmethod
    def no_duplicates(cls, value: list[str]) -> list[str]:
        return unique(value)

    @field_validator("custom", mode="before")
    @classmethod
    def drop_blank_lines(cls, value: Any) -> Any:
        return [line.strip() for line in value if isinstance(line, str) and line.strip()] if isinstance(value, list) else value

    @model_validator(mode="after")
    def default_must_be_selected(self) -> "PersonasConfig":
        if self.default_persona not in self.presets:
            self.default_persona = None
        return self


class StackConfig(Strict):
    backend: lit(o.BACKENDS) = "python"
    frontend: lit(o.FRONTENDS) = "none"
    styling: lit(o.STYLING) = "none"
    integrations: list[lit(o.INTEGRATIONS)] = []
    stripe_secret_key: Secret
    email_provider: lit(o.EMAIL_PROVIDERS) = "ses"
    email_aws_profile: Text
    email_aws_region: Text
    email_from: Text
    email_api_key: Secret
    domain_source: lit(o.DOMAIN_SOURCES) = "none"
    domain_name: Text
    domain_aws_profile: Text

    @field_validator("integrations")
    @classmethod
    def no_duplicates(cls, value: list[str]) -> list[str]:
        return unique(value)


class DataConfig(Strict):
    store: lit(o.DATA_STORES) = "sqlite"
    cache: lit(o.CACHES) = "none"
    access: lit(o.DATA_ACCESS) = "orm"
    tenancy: lit(o.TENANCY) = "single"
    seed: bool = False


class QualityConfig(Strict):
    unit: lit(o.UNIT_TESTS) = "auto"
    browser: lit(o.BROWSER_TESTS) = "playwright"
    lint: lit(o.LINTERS) = "auto"
    typecheck: bool = True
    coverage_percent: Annotated[int | None, Field(default=None, ge=1, le=100)]


RateLimit = Annotated[int | None, Field(default=None, ge=1, le=100_000)]


class FileLog(Strict):
    path: str = "logs/app.log"
    level: lit(o.LOG_LEVELS) = "INFO"
    format: lit(o.LOG_FORMATS) = "text_est_lineno_func"
    rotation_mode: lit(o.ROTATION_MODES) = "size"
    max_bytes: Annotated[int, Field(ge=1_024, le=10_737_418_240)] = 1_048_576
    backup_count: Annotated[int, Field(ge=0, le=1_000)] = 3
    when: lit(o.ROTATION_WHEN) = "midnight"
    rate_limit_per_sec: RateLimit
    burst: RateLimit


class StdoutLog(Strict):
    level: lit(o.LOG_LEVELS) = "INFO"
    format: lit(o.LOG_FORMATS) = "text_est_lineno_func"
    rate_limit_per_sec: RateLimit
    burst: RateLimit


class SyslogLog(Strict):
    address: str = "localhost:514"
    socktype: lit(o.SYSLOG_SOCKTYPES) = "udp"
    facility: lit(o.SYSLOG_FACILITIES) = "user"
    level: lit(o.LOG_LEVELS) = "WARNING"
    format: lit(o.LOG_FORMATS) = "syslog_rfc5424"
    rate_limit_per_sec: RateLimit
    burst: RateLimit


class RestLog(Strict):
    endpoint: Text
    batch_size: Annotated[int, Field(ge=1, le=10_000)] = 50
    flush_interval_sec: Annotated[int, Field(ge=1, le=3_600)] = 5
    max_queue: Annotated[int, Field(ge=10, le=1_000_000)] = 10_000
    max_payload_bytes: Annotated[int, Field(ge=1_024, le=104_857_600)] = 1_048_576
    api_token: Secret
    level: lit(o.LOG_LEVELS) = "WARNING"
    format: lit(o.LOG_FORMATS) = "json_structured"
    rate_limit_per_sec: RateLimit
    burst: RateLimit


class DatabaseLog(Strict):
    engine: lit(o.DB_LOG_ENGINES) = "sqlite"
    table: Annotated[str, Field(pattern=r"^[A-Za-z_][A-Za-z0-9_]{0,62}$")] = "app_logs"
    retention_days: Annotated[int, Field(ge=1, le=3_650)] = 30
    max_rows: Annotated[int | None, Field(default=None, ge=1_000)]
    level: lit(o.LOG_LEVELS) = "INFO"
    rate_limit_per_sec: RateLimit
    burst: RateLimit


class LogsConfig(Strict):
    destinations: list[lit(o.LOG_DESTINATIONS)] = ["file", "stdout"]
    file: FileLog = FileLog()
    stdout: StdoutLog = StdoutLog()
    syslog: SyslogLog = SyslogLog()
    rest_api: RestLog = RestLog()
    database: DatabaseLog = DatabaseLog()
    traces: bool = False

    @field_validator("destinations")
    @classmethod
    def no_duplicates(cls, value: list[str]) -> list[str]:
        return unique(value)


class EnvVar(Strict):
    name: Annotated[str, Field(pattern=ENV_NAME_PATTERN)]
    value: Annotated[str | None, Field(default=None, max_length=20_000)] = None
    secret: bool = False


class EnvConfig(Strict):
    vars: list[EnvVar] = []

    @field_validator("vars")
    @classmethod
    def unique_names(cls, value: list[EnvVar]) -> list[EnvVar]:
        names = [item.name for item in value]
        if len(names) != len(set(names)):
            raise ValueError("duplicate environment variable names")
        return value


class DocsConfig(Strict):
    files: list[lit(o.DOC_FILES)] = ["README.md", "CONTRIBUTING.md", "CHANGELOG.md"]
    output_formats: list[lit(o.DOC_FORMATS)] = ["markdown"]
    diagram_language: lit(o.DIAGRAM_LANGUAGES) = "mermaid"
    docs_site: lit(o.DOC_SITES) = "none"
    pagination: lit(o.PAGINATION) = "cursor"
    api_versioning: lit(o.API_VERSIONING) = "none"
    license: lit(o.LICENSES) = "proprietary"
    releases: lit(o.RELEASES) = "none"

    @field_validator("files", "output_formats")
    @classmethod
    def no_duplicates(cls, value: list[str]) -> list[str]:
        return unique(value)


class ProjectConfig(Strict):
    project_slug: Annotated[str | None, Field(default=None, pattern=SLUG_PATTERN)]
    model: ModelConfig = ModelConfig()
    scm: ScmConfig = ScmConfig()
    auth: AuthConfig = AuthConfig()
    ui: UiConfig = UiConfig()
    target: TargetConfig = TargetConfig()
    personas: PersonasConfig = PersonasConfig()
    stack: StackConfig = StackConfig()
    data: DataConfig = DataConfig()
    logs: LogsConfig = LogsConfig()
    quality: QualityConfig = QualityConfig()
    docs: DocsConfig = DocsConfig()
    env: EnvConfig = EnvConfig()

    @model_validator(mode="before")
    @classmethod
    def migrate_roles(cls, data: Any) -> Any:
        """Configs saved before 0.3 have a `roles` section; its entries become custom personas."""
        if isinstance(data, dict) and "roles" in data:
            data = dict(data)
            items = (data.pop("roles") or {}).get("items") or []
            data.setdefault("personas", {"custom": items})
        return data

    @model_validator(mode="before")
    @classmethod
    def migrate_stack_chips(cls, data: Any) -> Any:
        """Configs saved before 0.4 keep a flat `stack.components` list. The list fully decided Build and Data, so a
        missing backend or database chip means none. CI, Playwright, and lint were never real decisions there and
        keep their new defaults."""
        if not isinstance(data, dict) or not isinstance(data.get("stack"), dict) or "components" not in data["stack"]:
            return data
        data = dict(data)
        stack = dict(data["stack"])
        chips = set(stack.pop("components") or [])

        def section(name: str) -> dict[str, Any]:
            data[name] = dict(data.get(name) or {})
            return data[name]

        if chips & {"python", "fastapi", "pydantic"}:
            stack["backend"] = "python"
        elif "nodejs" in chips:
            stack["backend"] = "node"
        else:
            stack["backend"] = "none"
        stack["frontend"] = next((f for f in ("nextjs", "react", "swiftui") if f in chips), "none")
        stack["styling"] = "tailwind" if "tailwind" in chips else "none"
        stack["integrations"] = ["stripe"] if "stripe" in chips else []
        data["stack"] = stack

        db = section("data")
        db["store"] = next((s for chip, s in (("supabase", "supabase"), ("postgresql", "postgres"), ("sqlite", "sqlite")) if chip in chips), "none")
        db["cache"] = "redis" if "redis" in chips else "none"
        db["access"] = "orm" if "orm" in chips else "sql"
        if "opentelemetry" in chips:
            section("logs")["traces"] = True
        if "docker" in chips:
            target = section("target")
            if target.get("kind", "local") == "local":
                target["local"] = {**(target.get("local") or {}), "runtime": "docker_compose"}
        return data

    def languages(self) -> list[str]:
        """Languages implied by Build, in a stable order."""
        found: list[str] = []
        if self.stack.backend == "python":
            found.append("python")
        if self.stack.backend == "node" or self.stack.frontend in o.WEB_FRONTENDS:
            found.append("typescript")
        if self.stack.frontend == "swiftui":
            found.append("swift")
        return found

    def has_http_api(self) -> bool:
        return self.stack.backend != "none" or self.stack.frontend == "nextjs" or "api" in self.ui.surfaces

    def has_visual_ui(self) -> bool:
        return bool(o.VISUAL_SURFACES & set(self.ui.surfaces))

    def has_web_ui(self) -> bool:
        return "web" in self.ui.surfaces

    def unit_frameworks(self) -> list[str]:
        if self.quality.unit == "auto":
            return [o.UNIT_BY_LANGUAGE[lang] for lang in self.languages()]
        return [] if self.quality.unit == "none" else [self.quality.unit]

    def linters(self) -> list[str]:
        if self.quality.lint == "auto":
            return [o.LINT_BY_LANGUAGE[lang] for lang in self.languages()]
        return [] if self.quality.lint == "none" else [self.quality.lint]


def secret_paths(model: type[BaseModel] = ProjectConfig, prefix: str = "") -> list[str]:
    paths: list[str] = []
    for name, field in model.model_fields.items():
        path = f"{prefix}{name}"
        extra = field.json_schema_extra if isinstance(field.json_schema_extra, dict) else {}
        if extra.get("secret"):
            paths.append(path)
            continue
        annotation = field.annotation
        if isinstance(annotation, type) and issubclass(annotation, BaseModel):
            paths += secret_paths(annotation, f"{path}.")
    return paths


SECRET_PATHS = secret_paths()

# --- API envelopes -----------------------------------------------------------


class ProjectConfigResponse(BaseModel):
    project_id: str
    config: ProjectConfig
    has_secret: dict[str, bool]
    missing_required: list[str]
    summaries: dict[str, str]


class ProjectConfigUpdate(Strict):
    config: ProjectConfig


class CloneRequest(Strict):
    source_project_id: Annotated[str, Field(pattern=PROJECT_ID_PATTERN)]


class ContextItem(Strict):
    kind: Literal["link", "document", "api-doc"]
    value: Annotated[str, Field(min_length=1, max_length=4_096)]


class PromptRequest(Strict):
    title: Annotated[str, Field(max_length=300)] = "untitled"
    body: Annotated[str, Field(max_length=500_000)] = ""
    context: list[ContextItem] = []


class CompileResponse(BaseModel):
    prompt: str


class LaunchRequest(PromptRequest):
    folder_name: Annotated[str | None, Field(default=None, max_length=120)]
    start_agent: bool = False


class LaunchResponse(BaseModel):
    folder: str
    prompt_path: str
    files: list[str]
    git_committed: bool
    opened_with: str
    agent_started: bool
    warnings: list[str]


class OptimizeResponse(BaseModel):
    text: str
    model_id: str
    context_sources: list[str]
    context_markdown: str


class ModelOption(BaseModel):
    id: str
    display_name: str
    description: str = ""
    params: list[ModelParam] = []


class ModelsResponse(BaseModel):
    models: list[ModelOption] = Field(max_length=24)
    source: Literal["live", "fallback"]
    error: str | None = None


class HealthResponse(BaseModel):
    status: Literal["ok"]
    version: str


class EnvRevealResponse(BaseModel):
    name: str
    value: str
    secret: bool


# --- Catalog -----------------------------------------------------------------


class Condition(BaseModel):
    key: str | None = None
    equals: Any = None
    contains: str | None = None
    one_of: list[str] | None = None
    all: list[Condition] | None = None
    any: list[Condition] | None = None


class OptionSpec(BaseModel):
    id: str
    label: str
    description: str = ""
    details: str | None = None
    exclusive: bool = False
    preview: ThemePreview | None = None


class LinkSpec(BaseModel):
    label: str
    url: str = ""
    kind: Literal["external", "oauth_helper"] = "external"
    provider: str | None = None


FieldKind = Literal["select", "multiselect", "text", "secret", "boolean", "number", "list", "color", "envlist"]


class FieldSpec(BaseModel):
    key: str
    label: str
    kind: FieldKind
    required: bool = False
    description: str = ""
    hint: str | None = None
    placeholder: str | None = None
    options: list[OptionSpec] = []
    instructions: list[str] = []
    links: list[LinkSpec] = []
    env: str | None = None
    prefill_source: str | None = None
    visible_when: Condition | None = None
    options_from: str | None = None
    accent_from: str | None = None


class GroupSpec(BaseModel):
    id: str
    title: str
    description: str = ""
    instructions: list[str] = []
    links: list[LinkSpec] = []
    visible_when: Condition | None = None
    fields: list[FieldSpec] = []


class ComponentSpec(BaseModel):
    id: str
    label: str
    description: str
    selection: Literal["single", "multiple", "settings", "none"]
    empty_state: str | None = None
    groups: list[GroupSpec] = []


class IdentitySummary(BaseModel):
    github_user: str | None = None
    gitlab_user: str | None = None
    git_name: str | None = None
    git_email: str | None = None
    ssh_keys: list[str] = []
    aws_profiles: list[str] = []
    aws_default_region: str | None = None
    vercel_cli_linked: bool = False
    cursor_mcp_servers: list[str] = []
    apple_team_ids: list[str] = []
    container_runtimes: list[str] = []


class CatalogResponse(BaseModel):
    version: str
    components: list[ComponentSpec]
    identities: IdentitySummary
    models: list[ModelOption] = []
    models_source: Literal["live", "fallback"]
    models_error: str | None = None
