"""Generate shared prompt catalog, defaults, themes, options, and compile fixtures from the /tmp oracle."""

from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT))

from app.catalog import build, missing_required, summaries  # noqa: E402
from app.compiler import compile_prompt  # noqa: E402
from app.models import IdentitySummary, ProjectConfig, PromptRequest  # noqa: E402
from app.options import (  # noqa: E402
    ACCENT_SWATCHES,
    API_VERSIONING,
    APP_DISTRIBUTION,
    APP_PLATFORMS,
    AUTH_PROVIDERS,
    AUTHZ_MODELS,
    AWS_COMPUTE,
    AWS_INSTANCE_TYPES,
    AWS_REGIONS,
    BACKENDS,
    BROWSER_TESTS,
    CACHES,
    CONTAINER_BASE_IMAGES,
    CONTAINER_REGISTRIES,
    CONTAINER_RUNTIMES,
    DATA_ACCESS,
    DATA_STORES,
    DENSITY,
    DIAGRAM_LANGUAGES,
    DOC_FILES,
    DOC_FORMATS,
    DOC_SITES,
    DOMAIN_SOURCES,
    EMAIL_PROVIDERS,
    FRONTENDS,
    INTEGRATIONS,
    LICENSES,
    LINT_BY_LANGUAGE,
    LINTERS,
    LOCAL_RUNTIMES,
    LOCALES,
    LOG_DESTINATIONS,
    LOG_FORMATS,
    LOG_LEVELS,
    MULTI_ARCH,
    PAGINATION,
    PASSWORD_HASHES,
    PERSONAS,
    RELEASES,
    REPO_VISIBILITY,
    ROTATION_MODES,
    ROTATION_WHEN,
    SCM_PROVIDERS,
    SESSION_STRATEGIES,
    STYLING,
    SURFACES,
    SYSLOG_FACILITIES,
    SYSLOG_SOCKTYPES,
    SYSTEMD_HARDENING,
    SYSTEMD_RESTART,
    SYSTEMD_UNIT_TYPES,
    TARGETS,
    TENANCY,
    UNIT_BY_LANGUAGE,
    UNIT_TESTS,
    VERCEL_FRAMEWORKS,
    VERCEL_REGIONS,
    VERCEL_STORAGE,
    DB_LOG_ENGINES,
)
from app.themes import THEMES  # noqa: E402

SHARED = ROOT.parent.parent / "shared"
EMPTY_IDS = IdentitySummary()


def dump(path: Path, payload: object) -> None:
    path.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def option_map(choices) -> list[dict[str, str]]:
    return [{"id": item.id, "label": item.label, "description": item.description} for item in choices]


def config_with(**overrides) -> ProjectConfig:
    data = ProjectConfig().model_dump(mode="json")
    for key, value in overrides.items():
        node = data
        parts = key.split(".")
        for part in parts[:-1]:
            node = node[part]
        node[parts[-1]] = value
    return ProjectConfig.model_validate(data)


def fixture(name: str, config: ProjectConfig, title: str, body: str, context: list[dict] | None = None, ids: IdentitySummary | None = None) -> dict:
    ids = ids or EMPTY_IDS
    request = PromptRequest(title=title, body=body, context=context or [])
    catalog = build(ids, [], "fallback", None)
    dumped = config.model_dump(mode="json")
    return {
        "name": name,
        "title": title,
        "body": body,
        "context": context or [],
        "identities": ids.model_dump(mode="json"),
        "config": dumped,
        "prompt": compile_prompt(config, request, ids),
        "summaries": summaries(config, []),
        "missingRequired": missing_required(catalog, dumped, {}),
    }


def main() -> None:
    catalog = build(EMPTY_IDS, [], "fallback", None)
    dump(SHARED / "prompt-catalog.json", catalog.model_dump(mode="json"))
    dump(SHARED / "prompt-defaults.json", ProjectConfig().model_dump(mode="json"))
    dump(
        SHARED / "prompt-themes.json",
        [
            {
                "id": theme.id,
                "label": theme.label,
                "summary": theme.summary,
                "markdown": theme.markdown(),
                "preview": theme.preview.model_dump(mode="json"),
            }
            for theme in THEMES
        ],
    )
    dump(
        SHARED / "prompt-options.json",
        {
            "scmProviders": option_map(SCM_PROVIDERS),
            "repoVisibility": option_map(REPO_VISIBILITY),
            "authProviders": option_map(AUTH_PROVIDERS),
            "sessionStrategies": option_map(SESSION_STRATEGIES),
            "passwordHashes": option_map(PASSWORD_HASHES),
            "personas": option_map(PERSONAS),
            "authzModels": option_map(AUTHZ_MODELS),
            "density": option_map(DENSITY),
            "surfaces": option_map(SURFACES),
            "accentSwatches": option_map(ACCENT_SWATCHES),
            "locales": option_map(LOCALES),
            "targets": option_map(TARGETS),
            "localRuntimes": option_map(LOCAL_RUNTIMES),
            "vercelFrameworks": option_map(VERCEL_FRAMEWORKS),
            "vercelRegions": option_map(VERCEL_REGIONS),
            "vercelStorage": option_map(VERCEL_STORAGE),
            "awsRegions": option_map(AWS_REGIONS),
            "awsCompute": option_map(AWS_COMPUTE),
            "awsInstanceTypes": option_map(AWS_INSTANCE_TYPES),
            "appPlatforms": option_map(APP_PLATFORMS),
            "appDistribution": option_map(APP_DISTRIBUTION),
            "systemdUnitTypes": option_map(SYSTEMD_UNIT_TYPES),
            "systemdRestart": option_map(SYSTEMD_RESTART),
            "systemdHardening": option_map(SYSTEMD_HARDENING),
            "containerRuntimes": option_map(CONTAINER_RUNTIMES),
            "containerBaseImages": option_map(CONTAINER_BASE_IMAGES),
            "containerRegistries": option_map(CONTAINER_REGISTRIES),
            "multiArch": option_map(MULTI_ARCH),
            "backends": option_map(BACKENDS),
            "frontends": option_map(FRONTENDS),
            "styling": option_map(STYLING),
            "integrations": option_map(INTEGRATIONS),
            "emailProviders": option_map(EMAIL_PROVIDERS),
            "domainSources": option_map(DOMAIN_SOURCES),
            "dataStores": option_map(DATA_STORES),
            "caches": option_map(CACHES),
            "dataAccess": option_map(DATA_ACCESS),
            "tenancy": option_map(TENANCY),
            "unitTests": option_map(UNIT_TESTS),
            "browserTests": option_map(BROWSER_TESTS),
            "linters": option_map(LINTERS),
            "unitByLanguage": UNIT_BY_LANGUAGE,
            "lintByLanguage": LINT_BY_LANGUAGE,
            "logDestinations": option_map(LOG_DESTINATIONS),
            "logLevels": option_map(LOG_LEVELS),
            "logFormats": option_map(LOG_FORMATS),
            "rotationModes": option_map(ROTATION_MODES),
            "rotationWhen": option_map(ROTATION_WHEN),
            "syslogFacilities": option_map(SYSLOG_FACILITIES),
            "syslogSocktypes": option_map(SYSLOG_SOCKTYPES),
            "dbLogEngines": option_map(DB_LOG_ENGINES),
            "docFiles": option_map(DOC_FILES),
            "docFormats": option_map(DOC_FORMATS),
            "diagramLanguages": option_map(DIAGRAM_LANGUAGES),
            "docSites": option_map(DOC_SITES),
            "pagination": option_map(PAGINATION),
            "apiVersioning": option_map(API_VERSIONING),
            "licenses": option_map(LICENSES),
            "releases": option_map(RELEASES),
        },
    )

    github_ids = IdentitySummary(github_user="octocat", git_name="Octo Cat", git_email="octo@example.com")
    fixtures = [
        fixture("defaults", ProjectConfig(), "Harbor", "Build a notes inbox."),
        fixture(
            "github-identity",
            ProjectConfig(),
            "Harbor",
            "Build a notes inbox.",
            ids=github_ids,
        ),
        fixture(
            "api-only-local-git",
            config_with(**{"scm.provider": "local", "ui.surfaces": ["api"], "stack.frontend": "none", "quality.browser": "none"}),
            "Ledger",
            "Expose a JSON API for invoices.",
        ),
        fixture(
            "vercel-next-stripe",
            config_with(
                **{
                    "ui.surfaces": ["web"],
                    "ui.theme": "memphis",
                    "ui.accent_override": "#0052CC",
                    "stack.backend": "python",
                    "stack.frontend": "nextjs",
                    "stack.styling": "tailwind",
                    "stack.integrations": ["stripe", "email"],
                    "stack.email_provider": "ses",
                    "stack.domain_source": "vercel",
                    "stack.domain_name": "notes.example.com",
                    "target.kind": "vercel",
                    "data.store": "postgres",
                    "auth.providers": ["google"],
                    "personas.presets": ["owner", "user"],
                    "personas.default_persona": "user",
                }
            ),
            "Checkout",
            "Sell a monthly plan.",
            context=[{"kind": "link", "value": "https://stripe.com/docs"}],
        ),
        fixture(
            "aws-workspace-redis",
            config_with(
                **{
                    "target.kind": "aws",
                    "target.aws.domain": "app.example.com",
                    "data.store": "postgres",
                    "data.cache": "redis",
                    "data.tenancy": "workspace",
                    "data.seed": True,
                    "logs.traces": True,
                    "quality.coverage_percent": 80,
                    "docs.license": "mit",
                    "docs.releases": "semver",
                    "env.vars": [{"name": "FEATURE_FLAG", "value": "on", "secret": False}],
                }
            ),
            "Tenants",
            "Isolate every query by workspace.",
        ),
        fixture(
            "empty-instructions",
            ProjectConfig(),
            "Blank",
            "   ",
        ),
    ]
    dump(
        SHARED / "prompt-compile-fixtures.json",
        {
            "note": "Compiled prompts from tools/prompt-engine. The web (web/src/promptProject.ts) and Swift (Dear/Integrations/PromptProject.swift) compilers must match these texts.",
            "cases": fixtures,
        },
    )
    print(f"wrote catalog, defaults, themes, options, and {len(fixtures)} compile cases")


if __name__ == "__main__":
    main()
