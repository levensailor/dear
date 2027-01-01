import {
  asBool, asList, asNumber, asString, catalogFields, catalogFor, descriptionOf, emptyIdentities, evaluate, getPath, hasHttpApi, hasVisualUi,
  hasWebUi, labelOf, linters, macUsesTauri, matchIntent, mergeConfig, shipClients, shipServer, storeClients, themeById, unitFrameworks, WEB_FRONTENDS, type PromptConfig,
  type PromptContext, type PromptIdentities,
} from './promptCatalog.ts';
import { untitledPrompt } from './prompts.ts';
import { leadingHeading } from './markdownTree.ts';

export type { PromptConfig, PromptContext, PromptIdentities };

const heading = /^#{1,6}(?:\s+|$)/;
const INLINE_LIMIT = 32 * 1024;

export function promptNoteBody(title: string, instructions: string, context: PromptContext[] = []): string {
  const name = title.replace(/[\r\n]+/g, ' ').trim() || untitledPrompt;
  const body = instructions.replaceAll('\r\n', '\n').trimEnd();
  const lines = [`# ${name}`, '', body];
  if (context.length) {
    lines.push('', '## Context');
    for (const item of context) {
      if (item.kind === 'link') lines.push(`- Link: <${item.value}>`);
      else if (item.kind === 'api-doc') lines.push(`- API documentation: <${item.value}>`);
      else if (item.kind === 'folder') lines.push(`- Folder: \`${item.value}\``);
      else lines.push(`- Document: \`${item.value}\``);
    }
  }
  return `${lines.join('\n').trimEnd()}\n`;
}

export function readPromptNote(note: { title: string; body: string }): { title: string; instructions: string; context: PromptContext[] } {
  const text = note.body.replaceAll('\r\n', '\n');
  const lines = text.split('\n');
  const blank = (line: string) => !line.trim();
  let title = '';
  let start = lines.findIndex(line => !blank(line));
  if (start < 0) start = lines.length;
  const leading = leadingHeading(lines);
  if (leading) {
    const first = lines[leading.first].trim();
    title = leading.last === leading.first ? first.replace(heading, '').trim() : first;
    start = leading.last + 1;
  }
  while (start < lines.length && blank(lines[start])) start += 1;
  const rest = lines.slice(start);
  const split = rest.findIndex(line => /^##\s+Context\s*$/.test(line.trim()));
  const instructionLines = split >= 0 ? rest.slice(0, split) : rest;
  const context = split >= 0 ? parseContext(rest.slice(split + 1)) : [];
  const fallback = note.title === 'Untitled' ? '' : note.title;
  return { title: title || fallback || untitledPrompt, instructions: instructionLines.join('\n').trimEnd(), context };
}

function parseContext(lines: string[]): PromptContext[] {
  const items: PromptContext[] = [];
  for (const line of lines) {
    const trimmed = line.trim();
    const link = trimmed.match(/^- Link: <(.+)>$/);
    const api = trimmed.match(/^- API documentation: <(.+)>$/);
    const doc = trimmed.match(/^- Document: `(.+)`$/);
    const folder = trimmed.match(/^- Folder: `(.+)`$/);
    if (link) items.push({ kind: 'link', value: link[1] });
    else if (api) items.push({ kind: 'api-doc', value: api[1] });
    else if (folder) items.push({ kind: 'folder', value: folder[1] });
    else if (doc) items.push({ kind: 'document', value: doc[1] });
  }
  return items;
}

function hasCi(config: PromptConfig): boolean {
  return asBool(getPath(config, 'scm.ci')) && asString(getPath(config, 'scm.provider')) !== 'local';
}

function scmLines(config: PromptConfig, ids: PromptIdentities): string[] {
  const provider = asString(getPath(config, 'scm.provider'));
  if (provider === 'local') return ['Source control: local git repository only, branch `main`. Do not create a remote.'];
  const org = asString(getPath(config, 'scm.org_or_namespace'));
  const owner = org ? ` under \`${org}\`` : '';
  const branching = 'Later changes go through a feature branch and a pull or merge request.';
  if (provider === 'github') {
    const cred = asBool(getPath(config, 'scm.use_saved_identity')) && ids.github_user
      ? `Authenticate with the existing \`gh\` CLI login (${ids.github_user}).`
      : 'Authenticate with `GITHUB_TOKEN` from `.env` (`gh auth login --with-token`).';
    const ci = asBool(getPath(config, 'scm.ci')) ? ' Add a GitHub Actions workflow that runs the quality gates on every push and pull request.' : '';
    return [`Source control: GitHub, ${asString(getPath(config, 'scm.repo_visibility'))} repository${owner}. Create it with \`gh repo create\` and push \`main\`.${ci} ${branching} ${cred}`];
  }
  const cred = asBool(getPath(config, 'scm.use_saved_identity')) && ids.gitlab_user
    ? `Authenticate with the existing \`glab\` login (${ids.gitlab_user}).`
    : 'Authenticate with `GITLAB_TOKEN` from `.env`.';
  const ci = asBool(getPath(config, 'scm.ci')) ? ' Add a `.gitlab-ci.yml` pipeline that runs the quality gates on every push and merge request.' : '';
  return [`Source control: GitLab at \`${asString(getPath(config, 'scm.gitlab_host'))}\`, ${asString(getPath(config, 'scm.repo_visibility'))} project${owner}. Create it with \`glab repo create\` and push \`main\`.${ci} ${branching} ${cred}`];
}

function authLines(config: PromptConfig): string[] {
  const providers = asList(getPath(config, 'auth.providers'));
  if (providers.length === 1 && providers[0] === 'none') return ['Authentication: none. Every page is public.'];
  const lines = ["Authentication: show the signed-in user's name and avatar at the top right with a dropdown that includes Log out."];
  for (const provider of providers) {
    if (provider === 'local') {
      const mfa = asBool(getPath(config, 'auth.local.mfa')) ? ' with TOTP MFA' : '';
      lines.push(`Local accounts: email + password hashed with ${labelOf('passwordHashes', asString(getPath(config, 'auth.local.password_hash')))}${mfa}; ${labelOf('sessionStrategies', asString(getPath(config, 'auth.local.session_strategy')))} sessions expiring after ${asNumber(getPath(config, 'auth.local.session_ttl_hours'), 24)} h.`);
    } else if (provider === 'google') {
      lines.push('Google sign-in: OpenID Connect authorization-code flow with PKCE using GOOGLE_CLIENT_ID, GOOGLE_CLIENT_SECRET, GOOGLE_REDIRECT_URI, GOOGLE_SCOPES.');
    } else if (provider === 'microsoft') {
      lines.push('Microsoft sign-in: Entra ID authorization-code flow (MSAL) against tenant AZURE_TENANT_ID using AZURE_CLIENT_ID, AZURE_CLIENT_SECRET, AZURE_REDIRECT_URI, AZURE_SCOPES.');
    } else if (provider === 'webex') {
      lines.push('Webex sign-in: OAuth 2.0 via https://webexapis.com/v1/authorize and /v1/access_token using WEBEX_CLIENT_ID, WEBEX_CLIENT_SECRET, WEBEX_SCOPES, WEBEX_REDIRECT_URI; fetch the profile from /v1/people/me.');
    } else if (provider === 'apple') {
      lines.push('Sign in with Apple: authorization-code flow with response_mode=form_post; client_secret is an ES256 JWT signed with APPLE_PRIVATE_KEY (APPLE_TEAM_ID, APPLE_KEY_ID, APPLE_SERVICE_ID); redirect APPLE_REDIRECT_URI must be HTTPS.');
    }
  }
  return lines;
}

const CLIENT_LINES: Record<string, string> = {
  local_web: 'Client: Local web. Serve the browser UI from the local development server.',
  vercel_web: 'Client: Vercel web. Deploy the browser UI to Vercel with a preview URL for each branch.',
  macos: 'Client: macOS. Build a native SwiftUI Mac app.',
  ios: 'Client: iOS. Build a native SwiftUI iPhone app.',
  ipados: 'Client: iPadOS. Build a native SwiftUI iPad app.',
  tvos: 'Client: tvOS. Build a native SwiftUI Apple TV app.',
  rhel: 'Client: RHEL. Build a Tauri desktop app that wraps the web UI and package it for RHEL.',
  debian: 'Client: Debian. Build a Tauri desktop app that wraps the web UI and package it for Debian.',
  windows: 'Client: Windows. Build a Tauri desktop app that wraps the web UI and package it for Windows.',
};

function clientLines(config: PromptConfig): string[] {
  const clients = shipClients(config);
  const tauriMac = macUsesTauri(clients);
  const lines = clients.map(id => {
    if (id === 'macos') {
      return tauriMac
        ? 'Client: macOS. Build a Tauri desktop app that wraps the web UI and package it for macOS.'
        : 'Client: macOS. Build a native SwiftUI Mac app.';
    }
    return CLIENT_LINES[id] ?? `Client: ${labelOf('clients', id)}.`;
  });
  if (tauriMac) lines.push('Desktop clients share one Tauri app that wraps the web UI, including macOS.');
  const bundle = asString(getPath(config, 'target.app_store.bundle_id')) || 'TBD';
  const team = asString(getPath(config, 'target.app_store.team_id')) || 'TBD';
  const privacy = `Ship privacy policy (${asString(getPath(config, 'target.app_store.privacy_policy_url')) || 'TBD'}), terms (${asString(getPath(config, 'target.app_store.terms_url')) || 'TBD'}), and in-app account deletion plus a web page (${asString(getPath(config, 'target.app_store.data_deletion_url')) || 'TBD'}).`;
  if (clients.includes('macos')) {
    if (asString(getPath(config, 'target.app_store.macos_distribution')) === 'direct_notarized') {
      lines.push(`macOS distribution: Developer ID sign and notarize the Mac app, then publish the download yourself. Bundle ID \`${bundle}\`, team \`${team}\`.`);
    } else {
      lines.push(`macOS distribution: ship through TestFlight, then the Mac App Store. Bundle ID \`${bundle}\`, team \`${team}\`.`);
      lines.push(privacy);
      lines.push('Automate Mac App Store uploads with the App Store Connect API key (ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY).');
    }
  }
  if (storeClients(clients).length) {
    lines.push(`App Store: ship ${storeClients(clients).map(id => labelOf('clients', id)).join(', ')} through TestFlight, then the App Store. Bundle ID \`${bundle}\`, team \`${team}\`.`);
    if (!clients.includes('macos') || asString(getPath(config, 'target.app_store.macos_distribution')) === 'direct_notarized') {
      lines.push(privacy);
      lines.push('Automate uploads with the App Store Connect API key (ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY).');
    }
  }
  return lines.length ? lines : ['Clients: none. Build the server only.'];
}

function serverLines(config: PromptConfig): string[] {
  const server = shipServer(config);
  if (server === 'none') return ['Server: none. The clients do not call a server of their own.'];
  if (server === 'local') {
    const reload = asBool(getPath(config, 'target.local.hot_reload')) ? ' with hot reload' : '';
    return [`Server: run the API locally with ${labelOf('localRuntimes', asString(getPath(config, 'target.local.runtime')))} on port ${asNumber(getPath(config, 'target.local.port'), 8000)}${reload}. No deployment.`];
  }
  if (server === 'vercel') {
    const storage = asString(getPath(config, 'target.vercel.storage'));
    const extra = storage !== 'none' ? `, provision ${labelOf('vercelStorage', storage)} through the Vercel Marketplace` : '';
    const preset = matchIntent(config) ? '' : `, framework preset ${labelOf('vercelFrameworks', asString(getPath(config, 'target.vercel.framework')))}`;
    return [`Server: Vercel${preset}, functions in ${asString(getPath(config, 'target.vercel.region'))}${extra}. Link with \`vercel link\`, set env vars with \`vercel env add\`, and deploy previews per branch. Use VERCEL_TOKEN only for non-interactive deploys.`];
  }
  if (server === 'aws') {
    const compute = asString(getPath(config, 'target.aws.compute'));
    const size = compute === 'ec2_free_tier' ? ` (${asString(getPath(config, 'target.aws.instance_type'))})` : '';
    const domain = asString(getPath(config, 'target.aws.domain'));
    const serve = domain ? ` Serve it at ${domain} through Route 53 with TLS.` : '';
    return [`Server: AWS ${labelOf('awsCompute', compute)}${size} in ${asString(getPath(config, 'target.aws.region'))} using profile \`${asString(getPath(config, 'target.aws.profile')) || 'default'}\` (verify with \`aws sts get-caller-identity\`). Open ports ${asString(getPath(config, 'target.aws.ingress_ports'))} to 0.0.0.0/0 in a dedicated security group, get it running first and harden later.${serve}`];
  }
  if (server === 'systemd') {
    return [`Server: systemd ${asString(getPath(config, 'target.systemd.unit_type'))} unit on \`${asString(getPath(config, 'target.systemd.host'))}\`, running as \`${asString(getPath(config, 'target.systemd.service_user')) || 'app'}\` in \`${asString(getPath(config, 'target.systemd.working_directory')) || '/opt/app'}\`, Restart=${asString(getPath(config, 'target.systemd.restart'))}, hardening preset ${labelOf('systemdHardening', asString(getPath(config, 'target.systemd.hardening')))}. Ship the .service file in the repo and a deploy script that copies it, reloads, and enables it.`];
  }
  const registry = asString(getPath(config, 'target.container.registry'));
  const push = registry === 'local_only' ? 'Build locally only.' : `Push to ${labelOf('containerRegistries', registry)} with REGISTRY_USERNAME / REGISTRY_TOKEN.`;
  return [`Server: container on ${labelOf('containerRuntimes', asString(getPath(config, 'target.container.runtime')))} from ${labelOf('containerBaseImages', asString(getPath(config, 'target.container.base_image')))}, exposing port ${asNumber(getPath(config, 'target.container.expose_port'), 8000)}, built for ${labelOf('multiArch', asString(getPath(config, 'target.container.multi_arch')))} from a multi-stage Dockerfile. ${push} Run as a non-root user with a HEALTHCHECK.`];
}

function interfaceLines(config: PromptConfig): string[] {
  const surfaces = asList(getPath(config, 'ui.surfaces'));
  const lines = surfaces.length === 1 && surfaces[0] === 'api'
    ? ['Surfaces: API only. Build no user interface.']
    : [`Surfaces: ${surfaces.map(id => labelOf('surfaces', id)).join(', ')}.`];
  if (surfaces.includes('cli')) lines.push('CLI: `--help` on every command, output that pipes cleanly, and a non-zero exit code on failure.');
  lines.push(asString(getPath(config, 'ui.locale')) === 'externalized'
    ? 'Language: every user-facing string lives in locale files and is looked up by key, so adding a language is translation only.'
    : 'Language: one language; user-facing text may be written inline.');
  if (hasVisualUi(config)) lines.push('Accessibility: every control has an accessible label, everything works from the keyboard, and text meets WCAG AA contrast.');
  return lines;
}

function domainActive(config: PromptConfig): boolean {
  const vercel = shipServer(config) === 'vercel' || shipClients(config).includes('vercel_web');
  return vercel && asString(getPath(config, 'stack.domain_source')) !== 'none' && !!asString(getPath(config, 'stack.domain_name')).trim();
}

function emailLine(config: PromptConfig): string {
  if (asString(getPath(config, 'stack.email_provider')) === 'resend') {
    return "Email: send transactional mail through Resend's HTTP API with EMAIL_API_KEY behind one `send_email` function; templates live in the repo.";
  }
  const profile = asString(getPath(config, 'stack.email_aws_profile')) || 'default';
  const region = asString(getPath(config, 'stack.email_aws_region')).trim();
  const regionFlag = region ? ` --region ${region}` : '';
  const domain = domainActive(config) ? asString(getPath(config, 'stack.domain_name')).trim() : '';
  const sender = asString(getPath(config, 'stack.email_from')).trim() || (domain ? `no-reply@${domain}` : '');
  let identity: string;
  if (domain) {
    identity = `Create the sender yourself with \`aws sesv2 create-email-identity --email-identity ${domain} --profile ${profile}${regionFlag}\` (Easy DKIM), publish the three DKIM CNAME records it returns in the same DNS zone as the domain, and send from \`${sender}\`.`;
  } else if (sender) {
    identity = `Create the sender yourself with \`aws sesv2 create-email-identity --email-identity ${sender} --profile ${profile}${regionFlag}\`; tell the user to click the verification link SES emails to that address.`;
  } else {
    identity = 'Ask for a sender address, then create it with `aws sesv2 create-email-identity` and the same profile.';
  }
  const runtime = shipServer(config) === 'vercel' ? ' On Vercel, create an IAM user limited to `ses:SendEmail` and set its keys with `vercel env add`; the local profile does not exist there.' : '';
  return `Email: send transactional mail through Amazon SES v2 behind one \`send_email\` function, using AWS profile \`${profile}\` locally (no keys in \`.env\`). ${identity} New SES accounts start in the sandbox: check \`aws sesv2 get-account --profile ${profile}${regionFlag}\` and tell the user how to request production access if needed.${runtime} Templates live in the repo.`;
}

function domainLine(config: PromptConfig): string {
  const name = asString(getPath(config, 'stack.domain_name')).trim();
  const apex = name.split('.').slice(-2).join('.');
  const finish = `Do this last, after the first production deploy succeeds: run \`vercel domains add ${name}\`, then confirm \`vercel domains inspect ${name}\` reports a valid configuration and \`curl -sI https://${name}\` answers from the app.`;
  if (asString(getPath(config, 'stack.domain_source')) === 'vercel') {
    return `Domain: \`${name}\` is already in the user's Vercel account (check \`vercel domains ls\`). Vercel DNS is authoritative, so no records need hand-editing. ${finish}`;
  }
  const profile = asString(getPath(config, 'stack.domain_aws_profile')) || 'default';
  return `Domain: \`${name}\` is hosted in Route 53 (profile \`${profile}\`). Find the zone with \`aws route53 list-hosted-zones-by-name --dns-name ${apex} --profile ${profile}\`. Do not touch registration or nameservers. ${finish} Then UPSERT the record Vercel asks for with \`aws route53 change-resource-record-sets\` (apex: A to the IP shown by \`vercel domains inspect\`, normally 76.76.21.21; subdomain: CNAME to the target shown there, normally cname.vercel-dns.com), and re-run the inspect until it is valid.`;
}

function buildLines(config: PromptConfig): string[] {
  const backend = asString(getPath(config, 'stack.backend'));
  const frontend = asString(getPath(config, 'stack.frontend'));
  const lines = matchIntent(config)
    ? ['Stack: Match the intent. Choose the language, framework, and package manager from the instructions and the selected clients. Do not pick a stack that disagrees with them.']
    : [`Backend: ${labelOf('backends', backend)} (${descriptionOf('backends', backend)})`];
  if (!matchIntent(config) && (frontend !== 'none' || hasVisualUi(config))) lines.push(`Frontend: ${labelOf('frontends', frontend)} (${descriptionOf('frontends', frontend)})`);
  if (!matchIntent(config) && WEB_FRONTENDS.includes(frontend)) lines.push(`Styling: ${labelOf('styling', asString(getPath(config, 'stack.styling')))} (${descriptionOf('styling', asString(getPath(config, 'stack.styling')))})`);
  if (!matchIntent(config) && (shipServer(config) === 'vercel' || shipClients(config).includes('vercel_web'))) {
    lines.push(`Vercel framework preset: ${labelOf('vercelFrameworks', asString(getPath(config, 'target.vercel.framework')))} (${descriptionOf('vercelFrameworks', asString(getPath(config, 'target.vercel.framework')))})`);
  }
  const storage = ({ vercel: 'Vercel Blob', aws: 'S3' } as Record<string, string>)[shipServer(config)] ?? 'a local `uploads/` directory outside the web root';
  const queue = asString(getPath(config, 'data.cache')) === 'redis' ? `a Redis-backed queue (${backend === 'python' ? 'RQ' : 'BullMQ'})` : 'a jobs table polled by a worker process';
  const integrationLines: Record<string, string> = {
    stripe: 'Stripe: create Checkout sessions server-side with STRIPE_SECRET_KEY and fulfil orders only from a signature-verified webhook (add STRIPE_WEBHOOK_SECRET to `.env` once the endpoint exists).',
    email: emailLine(config),
    uploads: `File uploads: enforce size and content-type limits on the server, store objects in ${storage}, and serve them through short-lived signed URLs.`,
    jobs: `Background jobs: run slow work outside the request on ${queue}, with retries, backoff, and idempotent handlers.`,
    realtime: 'Realtime: push updates over WebSockets (server-sent events when one-way is enough), authenticated with the same session as HTTP.',
  };
  for (const item of asList(getPath(config, 'stack.integrations'))) if (integrationLines[item]) lines.push(integrationLines[item]);
  if (domainActive(config)) lines.push(domainLine(config));
  return lines;
}

function dataLines(config: PromptConfig): string[] {
  const store = asString(getPath(config, 'data.store'));
  const lines: string[] = [];
  if (store === 'none') {
    lines.push('Data: no database; keep state in files or memory.');
  } else {
    const connection = {
      sqlite: 'a file path from `DATABASE_PATH` (default `data/app.db`)',
      postgres: '`DATABASE_URL`',
      supabase: '`SUPABASE_URL` and `SUPABASE_KEY` (service key on the server only) with row-level security on every table',
    }[store] ?? '';
    let access: string;
    if (asString(getPath(config, 'data.access')) === 'sql') access = 'plain parameterized SQL in a small repository layer';
    else if (!matchIntent(config) && asString(getPath(config, 'stack.backend')) === 'python') access = 'SQLAlchemy 2.0 models and Alembic migrations';
    else if (!matchIntent(config) && languagesHasTs(config)) access = 'Prisma models and `prisma migrate`';
    else if (matchIntent(config)) access = 'the ORM that matches the chosen stack';
    else access = "the platform's standard ORM";
    lines.push(`Data: ${labelOf('dataStores', store)} through ${connection}, accessed with ${access}.`);
    const apply = shipServer(config) === 'vercel' && (store === 'postgres' || store === 'supabase')
      ? 'Apply them through the Supabase or Neon integration and keep a matching rollback.'
      : 'Also write each one as a plain SQL file the user runs by hand; never change the schema at startup.';
    lines.push(`Migrations: every schema change is a numbered migration in \`migrations/\`. ${apply}`);
    if (asString(getPath(config, 'data.tenancy')) === 'workspace') {
      lines.push("Tenancy: every table carries `workspace_id`, every query filters by the caller's workspace, and a test proves one workspace cannot read another's rows.");
    }
    if (asBool(getPath(config, 'data.seed'))) lines.push('Seed: a `seed` script fills a fresh database with realistic sample data for development.');
  }
  if (asString(getPath(config, 'data.cache')) === 'redis') lines.push('Cache: Redis through `REDIS_URL` for caching and rate limits.');
  return lines;
}

function languagesHasTs(config: PromptConfig): boolean {
  return asString(getPath(config, 'stack.backend')) === 'node' || WEB_FRONTENDS.includes(asString(getPath(config, 'stack.frontend')));
}

function languagesFromClients(config: PromptConfig): string[] {
  const found: string[] = [];
  if (shipServer(config) !== 'none') found.push('python');
  const clients = shipClients(config);
  if (clients.some(id => id === 'local_web' || id === 'vercel_web' || id === 'rhel' || id === 'debian' || id === 'windows') || macUsesTauri(clients)) found.push('typescript');
  return found;
}

function logsLines(config: PromptConfig): string[] {
  const destinations = asList(getPath(config, 'logs.destinations'));
  if (!destinations.length) return [];
  const lines = ['Logging (Python `logging` module, one handler per destination on the root logger; timestamps in America/New_York):'];
  const rate = (prefix: string) => {
    const per = getPath(config, `${prefix}.rate_limit_per_sec`);
    if (typeof per !== 'number' || !per) return '';
    const burst = getPath(config, `${prefix}.burst`);
    return `, token-bucket filter ${per}/s burst ${typeof burst === 'number' && burst ? burst : per * 2}`;
  };
  for (const name of destinations) {
    if (name === 'file') {
      const mode = asString(getPath(config, 'logs.file.rotation_mode'));
      const rotation = mode === 'size'
        ? `RotatingFileHandler maxBytes=${asNumber(getPath(config, 'logs.file.max_bytes'))} backupCount=${asNumber(getPath(config, 'logs.file.backup_count'))}`
        : mode === 'timed'
          ? `TimedRotatingFileHandler when='${asString(getPath(config, 'logs.file.when'))}' backupCount=${asNumber(getPath(config, 'logs.file.backup_count'))}`
          : 'FileHandler (no rotation)';
      lines.push(`  - File \`${asString(getPath(config, 'logs.file.path'))}\`: ${rotation}, level ${asString(getPath(config, 'logs.file.level'))}, format ${labelOf('logFormats', asString(getPath(config, 'logs.file.format')))}${rate('logs.file')}.`);
    } else if (name === 'stdout') {
      lines.push(`  - Stdout: StreamHandler(sys.stdout), level ${asString(getPath(config, 'logs.stdout.level'))}, format ${labelOf('logFormats', asString(getPath(config, 'logs.stdout.format')))}${rate('logs.stdout')}.`);
    } else if (name === 'syslog') {
      lines.push(`  - Syslog: SysLogHandler address \`${asString(getPath(config, 'logs.syslog.address'))}\` over ${asString(getPath(config, 'logs.syslog.socktype')).toUpperCase()}, facility ${asString(getPath(config, 'logs.syslog.facility'))}, level ${asString(getPath(config, 'logs.syslog.level'))}, format ${labelOf('logFormats', asString(getPath(config, 'logs.syslog.format')))}${rate('logs.syslog')}.`);
    } else if (name === 'rest_api') {
      lines.push(`  - REST API: QueueHandler + QueueListener posting JSON batches of ${asNumber(getPath(config, 'logs.rest_api.batch_size'))} (or every ${asNumber(getPath(config, 'logs.rest_api.flush_interval_sec'))}s) to LOG_ENDPOINT with Bearer LOG_API_TOKEN; queue cap ${asNumber(getPath(config, 'logs.rest_api.max_queue'))} records, payload cap ${asNumber(getPath(config, 'logs.rest_api.max_payload_bytes'))} bytes, retry with backoff; level ${asString(getPath(config, 'logs.rest_api.level'))}${rate('logs.rest_api')}.`);
    } else if (name === 'database') {
      const maxRows = getPath(config, 'logs.database.max_rows');
      const cap = typeof maxRows === 'number' && maxRows ? `, max ${maxRows} rows` : '';
      lines.push(`  - Database: ${labelOf('dbLogEngines', asString(getPath(config, 'logs.database.engine')))} table \`${asString(getPath(config, 'logs.database.table'))}\` (ts, level, logger, file, line, func, message, extra JSON) behind a QueueHandler; delete rows older than ${asNumber(getPath(config, 'logs.database.retention_days'))} days${cap}; level ${asString(getPath(config, 'logs.database.level'))}${rate('logs.database')}.`);
    }
  }
  return lines;
}

function runtimeLines(config: PromptConfig): string[] {
  const lines = [...clientLines(config), ...serverLines(config)];
  if (asBool(getPath(config, 'target.health_check')) && shipServer(config) !== 'none') {
    const check = asString(getPath(config, 'data.store')) !== 'none' ? ' and a database check' : '';
    lines.push(`Health: \`GET /health\` returns 200 with the app version${check}; deploy probes and container HEALTHCHECKs use it.`);
  }
  if (asBool(getPath(config, 'logs.traces'))) lines.push('Tracing: OpenTelemetry auto-instrumentation exports traces and metrics over OTLP to `OTEL_EXPORTER_OTLP_ENDPOINT`.');
  return [...lines, ...logsLines(config)];
}

function qualityLines(config: PromptConfig): string[] {
  const gates: string[] = [];
  const units = unitFrameworks(config);
  if (units.length) gates.push(`Unit and API tests with ${units.map(id => labelOf('unitTests', id)).join(' and ')}.`);
  if (hasWebUi(config) && asString(getPath(config, 'quality.browser')) === 'playwright') gates.push('Playwright end-to-end tests that walk every main user flow in a real browser.');
  const lint = linters(config);
  if (lint.length) gates.push(`Lint and format with ${lint.map(id => labelOf('linters', id)).join(' and ')}.`);
  const langs = matchIntent(config)
    ? languagesFromClients(config)
    : [
      asString(getPath(config, 'stack.backend')) === 'python' ? 'python' : '',
      languagesHasTs(config) ? 'typescript' : '',
    ].filter(Boolean);
  const checkers = [['python', 'mypy for Python'], ['typescript', '`tsc --noEmit` for TypeScript']].filter(([lang]) => langs.includes(lang)).map(([, tool]) => tool);
  if (asBool(getPath(config, 'quality.typecheck')) && checkers.length) gates.push(`Type check with ${checkers.join(' and ')}.`);
  const coverage = getPath(config, 'quality.coverage_percent');
  if (typeof coverage === 'number' && coverage) gates.push(`Line coverage of at least ${coverage}%.`);
  if (!gates.length) return ['Quality gates: none requested.'];
  const where = hasCi(config) ? 'CI runs every gate on each push and a failing gate blocks the merge' : 'run every gate locally before each commit';
  return [`Quality gates (new behavior ships with a test; ${where}):`, ...gates.map(gate => `  - ${gate}`)];
}

function personaLines(config: PromptConfig): string[] {
  const presets = asList(getPath(config, 'personas.presets'));
  const custom = Array.isArray(getPath(config, 'personas.custom')) ? (getPath(config, 'personas.custom') as unknown[]).filter((item): item is string => typeof item === 'string') : [];
  if (!presets.length && !custom.length) return [];
  const lines = [
    `User personas (${labelOf('authzModels', asString(getPath(config, 'personas.authorization'))).toLowerCase()}). Store the persona on the account, enforce it on every API route with a single authorization dependency, hide UI the persona cannot use, and add tests proving each persona is denied what it should not do:`,
  ];
  for (const id of presets) lines.push(`  - ${labelOf('personas', id)}: ${descriptionOf('personas', id)}`);
  for (const entry of custom) {
    const [name, ...rest] = entry.split(':');
    lines.push(`  - ${name.trim()}: ${rest.join(':').trim() || 'define its permissions'}`);
  }
  const fallback = asString(getPath(config, 'personas.default_persona'));
  if (fallback) lines.push(`  - New sign-ups get ${labelOf('personas', fallback)}.${presets.includes('owner') && fallback !== 'owner' ? ' The first account becomes Owner.' : ''}`);
  if (asList(getPath(config, 'auth.providers')).join() === 'none') lines.push('  - Personas require sign-in: add local email + password accounts even though no Auth provider was chosen.');
  return lines;
}

function docsLines(config: PromptConfig): string[] {
  const lines: string[] = [];
  const files = asList(getPath(config, 'docs.files'));
  const formats = asList(getPath(config, 'docs.output_formats'));
  if (files.length) lines.push(`Documentation files: ${files.join(', ')}.`);
  if (formats.length) lines.push(`Docs delivered as: ${formats.map(id => labelOf('docFormats', id)).join(', ')}.`);
  lines.push(`Draw application flows and architecture in ${labelOf('diagramLanguages', asString(getPath(config, 'docs.diagram_language')))}.`);
  if (asString(getPath(config, 'docs.docs_site')) !== 'none') lines.push(`Publish a docs site with ${labelOf('docSites', asString(getPath(config, 'docs.docs_site')))}.`);
  if (hasHttpApi(config)) {
    const prefix = asString(getPath(config, 'docs.api_versioning')) === 'url_v1' ? ' under `/v1`' : '';
    lines.push(`API: JSON routes${prefix}; list endpoints use ${labelOf('pagination', asString(getPath(config, 'docs.pagination'))).toLowerCase()} pagination (${descriptionOf('pagination', asString(getPath(config, 'docs.pagination')))})`);
  }
  lines.push(asString(getPath(config, 'docs.license')) === 'proprietary'
    ? 'License: proprietary, all rights reserved; add no open-source LICENSE file.'
    : `License: ${labelOf('licenses', asString(getPath(config, 'docs.license')))}; add the LICENSE file and set it in the package metadata.`);
  if (asString(getPath(config, 'docs.releases')) === 'semver') lines.push('Releases: tag `vMAJOR.MINOR.PATCH`, publish release notes from CHANGELOG.md, and attach any built binaries.');
  return lines;
}

function standingRules(config: PromptConfig): string[] {
  const rules = ['Engineering rules:', '  - Validate every input at the boundary and reject what does not parse.'];
  if (hasHttpApi(config)) {
    rules.push('  - Errors return JSON `{"code": ..., "message": ...}` with the matching HTTP status; never leak stack traces.');
    rules.push('  - CORS allows only the origins listed in `CORS_ORIGINS`.');
  }
  rules.push('  - Read secrets only from the environment; never hardcode names or commit credentials.');
  rules.push('  - Add no infrastructure beyond what Data and Ship above describe.');
  rules.push('  - Commit and push after each change.');
  return rules;
}

export function envNames(config: PromptConfig, ids: PromptIdentities = emptyIdentities): string[] {
  const names: string[] = [];
  for (const { group, field } of catalogFields(catalogFor(ids))) {
    if (field.env && evaluate(group.visible_when, config) && evaluate(field.visible_when, config) && !names.includes(field.env)) names.push(field.env);
  }
  const vars = getPath(config, 'env.vars');
  if (Array.isArray(vars)) {
    for (const item of vars) {
      if (item && typeof item === 'object' && !Array.isArray(item) && typeof item.name === 'string' && !names.includes(item.name)) names.push(item.name);
    }
  }
  return names;
}

function renderContext(items: PromptContext[]): string {
  return items.map(item => {
    if (item.kind === 'link') return `- Link: <${item.value}>`;
    if (item.kind === 'api-doc') return `- API documentation: <${item.value}>`;
    if (item.kind === 'folder') return `- Folder: \`${item.value}\``;
    return `- Document: \`${item.value}\``;
  }).join('\n\n');
}

export function compilePrompt(config: PromptConfig, title: string, body: string, context: PromptContext[] = [], ids: PromptIdentities = emptyIdentities): string {
  const merged = mergeConfig(config);
  const sections = [`# ${title}`, '## Project configuration'];
  const bullets: string[] = [];
  bullets.push(...scmLines(merged, ids));
  bullets.push(...authLines(merged));
  bullets.push(...personaLines(merged));
  bullets.push(...interfaceLines(merged));
  bullets.push(...dataLines(merged));
  bullets.push(...qualityLines(merged));
  bullets.push(...buildLines(merged));
  bullets.push(...runtimeLines(merged));
  bullets.push(...docsLines(merged));
  const names = envNames(merged, ids);
  if (names.length) {
    bullets.push('Secrets and settings are provided in a gitignored `.env` (never hardcode or commit them; read them with python-dotenv or the platform\'s env store): ' + names.map(name => `\`${name}\``).join(', '));
  }
  bullets.push(...standingRules(merged));
  sections.push(bullets.map(line => line.startsWith('  ') ? line : `- ${line}`).join('\n'));
  if (hasVisualUi(merged)) {
    const theme = themeById(asString(getPath(merged, 'ui.theme')));
    const ui = [theme.markdown, '', `Density: ${labelOf('density', asString(getPath(merged, 'ui.density')))}.`];
    const accent = asString(getPath(merged, 'ui.accent_override'));
    if (accent) ui.push(`Replace the theme accent with ${accent}.`);
    ui.push("Generate a custom favicon that matches the theme and the app's purpose.");
    sections.push('## UI design', ui.join('\n'));
  }
  sections.push('## Instructions', body.trim() || '_No instructions yet._');
  if (context.length) sections.push('## Context', renderContext(context));
  return `${sections.join('\n\n')}\n`;
}

export { INLINE_LIMIT, mergeConfig };
