import catalogData from '../../shared/prompt-catalog.json' with { type: 'json' };
import defaultsData from '../../shared/prompt-defaults.json' with { type: 'json' };
import optionsData from '../../shared/prompt-options.json' with { type: 'json' };
import themesData from '../../shared/prompt-themes.json' with { type: 'json' };

export type Json = null | boolean | number | string | Json[] | { [key: string]: Json };
export type PromptConfig = { [key: string]: Json };
export type PromptIdentities = {
  github_user: string | null;
  gitlab_user: string | null;
  git_name: string | null;
  git_email: string | null;
  ssh_keys: string[];
  aws_profiles: string[];
  aws_default_region: string | null;
  vercel_cli_linked: boolean;
  cursor_mcp_servers: string[];
  apple_team_ids: string[];
  container_runtimes: string[];
};
export type PromptContext = { kind: 'link' | 'document' | 'folder' | 'api-doc'; value: string };
export type CatalogCondition = {
  key?: string | null;
  equals?: Json;
  contains?: string | null;
  missing?: string | null;
  one_of?: string[] | null;
  all?: CatalogCondition[] | null;
  any?: CatalogCondition[] | null;
};
export type CatalogOption = { id: string; label: string; description: string; details?: string | null; exclusive?: boolean; preview?: Json };
export type CatalogField = {
  key: string;
  label: string;
  kind: string;
  required?: boolean;
  description?: string;
  hint?: string | null;
  placeholder?: string | null;
  options?: CatalogOption[];
  instructions?: string[];
  links?: { label: string; url: string; kind?: string; provider?: string | null }[];
  env?: string | null;
  prefill_source?: string | null;
  visible_when?: CatalogCondition | null;
  options_from?: string | null;
  accent_from?: string | null;
};
export type CatalogGroup = { id: string; title: string; description?: string; instructions?: string[]; links?: CatalogField['links']; visible_when?: CatalogCondition | null; fields: CatalogField[] };
export type CatalogComponent = { id: string; label: string; description: string; selection: string; empty_state?: string | null; groups: CatalogGroup[] };
export type PromptCatalog = { version: string; components: CatalogComponent[]; identities: PromptIdentities };
export type PromptTheme = { id: string; label: string; summary: string; markdown: string; preview: Record<string, Json> };
export type OptionRow = { id: string; label: string; description: string };

export const promptCatalog = catalogData as PromptCatalog;
export const promptDefaults = defaultsData as PromptConfig;
export const promptThemes = themesData as PromptTheme[];
export const promptOptions = optionsData as Record<string, OptionRow[] | Record<string, string>>;
export const emptyIdentities: PromptIdentities = {
  github_user: null, gitlab_user: null, git_name: null, git_email: null, ssh_keys: [], aws_profiles: [],
  aws_default_region: null, vercel_cli_linked: false, cursor_mcp_servers: [], apple_team_ids: [], container_runtimes: [],
};

export const WEB_FRONTENDS = ['react', 'nextjs'];
export const VISUAL_SURFACES = new Set(['web', 'ios', 'ipados', 'macos', 'tvos', 'desktop']);
export const APPLE_CLIENTS = ['macos', 'ios', 'ipados', 'tvos'];
export const WEB_CLIENTS = ['local_web', 'vercel_web'];
export const DESKTOP_CLIENTS = ['rhel', 'debian', 'windows'];
export const SECRET_PATHS = [
  'scm.pat', 'auth.google.client_secret', 'auth.google.refresh_token', 'auth.microsoft.client_secret', 'auth.microsoft.refresh_token',
  'auth.webex.client_secret', 'auth.webex.bot_token', 'auth.webex.refresh_token', 'auth.apple.private_key',
  'target.vercel.token', 'target.aws.secret_access_key', 'target.app_store.asc_private_key', 'target.container.registry_token',
  'stack.stripe_secret_key', 'stack.email_api_key', 'logs.rest_api.api_token',
];

export function optionList(name: string): OptionRow[] {
  const value = promptOptions[name];
  return Array.isArray(value) ? value : [];
}

export function labelOf(name: string, value: string | null | undefined): string {
  return optionList(name).find(item => item.id === value)?.label ?? value ?? '';
}

export function descriptionOf(name: string, value: string | null | undefined): string {
  return optionList(name).find(item => item.id === value)?.description ?? '';
}

export function themeById(id: string): PromptTheme {
  return promptThemes.find(theme => theme.id === id) ?? promptThemes[0];
}

export function cloneConfig(config: PromptConfig = promptDefaults): PromptConfig {
  return JSON.parse(JSON.stringify(config)) as PromptConfig;
}

export function getPath(data: Json | undefined, path: string): Json | undefined {
  let node: Json | undefined = data;
  for (const part of path.split('.')) {
    if (!node || typeof node !== 'object' || Array.isArray(node)) return undefined;
    node = node[part];
  }
  return node;
}

export function setPath(data: PromptConfig, path: string, value: Json): void {
  const parts = path.split('.');
  let node: PromptConfig = data;
  for (const part of parts.slice(0, -1)) {
    const next = node[part];
    if (!next || typeof next !== 'object' || Array.isArray(next)) node[part] = {};
    node = node[part] as PromptConfig;
  }
  node[parts[parts.length - 1]] = value;
}

export function asString(value: Json | undefined): string {
  return typeof value === 'string' ? value : '';
}

export function asBool(value: Json | undefined): boolean {
  return value === true;
}

export function asNumber(value: Json | undefined, fallback = 0): number {
  return typeof value === 'number' && Number.isFinite(value) ? value : fallback;
}

export function asList(value: Json | undefined): string[] {
  return Array.isArray(value) ? value.filter((item): item is string => typeof item === 'string') : [];
}

export function mergeConfig(raw: unknown): PromptConfig {
  const base = cloneConfig();
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    applyShip(base);
    return base;
  }
  const incoming = raw as PromptConfig;
  const walk = (target: PromptConfig, source: PromptConfig) => {
    for (const [key, value] of Object.entries(source)) {
      if (value && typeof value === 'object' && !Array.isArray(value) && target[key] && typeof target[key] === 'object' && !Array.isArray(target[key])) {
        walk(target[key] as PromptConfig, value as PromptConfig);
      } else if (value !== undefined) {
        target[key] = value as Json;
      }
    }
  };
  walk(base, incoming);
  migrateShip(base, incoming);
  for (const path of SECRET_PATHS) setPath(base, path, null);
  const env = getPath(base, 'env.vars');
  if (Array.isArray(env)) {
    setPath(base, 'env.vars', env.map(item => {
      if (!item || typeof item !== 'object' || Array.isArray(item)) return item;
      return { ...item, value: item.secret ? null : item.value ?? null };
    }));
  }
  return base;
}

export function evaluate(condition: CatalogCondition | null | undefined, data: PromptConfig): boolean {
  if (!condition) return true;
  if (condition.all && !condition.all.every(item => evaluate(item, data))) return false;
  if (condition.any && !condition.any.some(item => evaluate(item, data))) return false;
  if (!condition.key) return true;
  const value = getPath(data, condition.key);
  if (condition.equals !== undefined && condition.equals !== null && value !== condition.equals) return false;
  if (condition.contains && !(Array.isArray(value) && value.includes(condition.contains))) return false;
  if (condition.missing && Array.isArray(value) && value.includes(condition.missing)) return false;
  if (condition.one_of && !condition.one_of.includes(typeof value === 'string' ? value : '')) return false;
  return true;
}

export function catalogFields(catalog: PromptCatalog = promptCatalog): { group: CatalogGroup; field: CatalogField }[] {
  return catalog.components.flatMap(component => component.groups.flatMap(group => group.fields.map(field => ({ group, field }))));
}

/** Pill order on the Prompts board. DNS stays in the catalog so compiled env order does not change. */
export const promptPillOrder = ['scm', 'env', 'ui', 'data', 'auth', 'quality', 'logs', 'integrations', 'docs', 'ship'] as const;

export function promptPills(catalog: PromptCatalog = promptCatalog): CatalogComponent[] {
  return promptPillOrder.flatMap(id => {
    const component = catalog.components.find(item => item.id === id);
    return component ? [component] : [];
  });
}

export function promptSheetGroups(componentID: string, catalog: PromptCatalog = promptCatalog): CatalogGroup[] {
  const component = catalog.components.find(item => item.id === componentID);
  if (!component) return [];
  if (componentID !== 'ship') return component.groups;
  const dns = catalog.components.find(item => item.id === 'dns');
  return [...component.groups, ...(dns?.groups ?? [])];
}

/** Catalog with saved-identity fields when this Mac already has a gh or glab login. */
export function catalogFor(ids: PromptIdentities = emptyIdentities, catalog: PromptCatalog = promptCatalog): PromptCatalog {
  const next = JSON.parse(JSON.stringify(catalog)) as PromptCatalog;
  next.identities = ids;
  const scm = next.components.find(component => component.id === 'scm');
  if (!scm) return next;
  const patch = (groupId: string, user: string | null, tool: string) => {
    if (!user) return;
    const group = scm.groups.find(item => item.id === groupId);
    const pat = group?.fields.find(field => field.key === 'scm.pat');
    if (!group || !pat) return;
    group.fields.unshift({
      key: 'scm.use_saved_identity',
      label: `Use saved identity (${user})`,
      kind: 'boolean',
      description: `Detected a logged-in ${group.title} CLI session on this Mac. The agent uses it instead of a token.`,
      hint: `Switch accounts or refresh scopes with \`${tool} auth login\` in Terminal.`,
      prefill_source: `${tool} auth status`,
    });
    pat.visible_when = { key: 'scm.use_saved_identity', equals: false };
    pat.required = true;
  };
  patch('github', ids.github_user, 'gh');
  patch('gitlab', ids.gitlab_user, 'glab');
  return next;
}

export function missingRequired(config: PromptConfig, hasSecret: Record<string, boolean>, catalog: PromptCatalog = promptCatalog): string[] {
  const missing: string[] = [];
  for (const { group, field } of catalogFields(catalog)) {
    if (!field.required || !evaluate(group.visible_when, config) || !evaluate(field.visible_when, config)) continue;
    if (field.kind === 'secret') {
      if (!hasSecret[field.key]) missing.push(field.key);
      continue;
    }
    const value = getPath(config, field.key);
    if (value === null || value === undefined || value === '' || (Array.isArray(value) && value.length === 0)) missing.push(field.key);
  }
  if (!asString(getPath(config, 'model.model_id'))) missing.push('model.model_id');
  return missing;
}

export function shipClients(config: PromptConfig): string[] {
  return asList(getPath(config, 'ship.clients'));
}

export function shipServer(config: PromptConfig): string {
  return asString(getPath(config, 'ship.server')) || 'none';
}

export function matchIntent(config: PromptConfig): boolean {
  return getPath(config, 'stack.match_intent') !== false;
}

export function macUsesTauri(clients: string[]): boolean {
  return clients.includes('macos') && clients.some(id => DESKTOP_CLIENTS.includes(id));
}

export function storeClients(clients: string[]): string[] {
  return clients.filter(id => id === 'ios' || id === 'ipados' || id === 'tvos');
}

export function surfacesFromClients(clients: string[]): string[] {
  const surfaces: string[] = [];
  if (clients.some(id => WEB_CLIENTS.includes(id))) surfaces.push('web');
  if (clients.includes('ios')) surfaces.push('ios');
  if (clients.includes('ipados')) surfaces.push('ipados');
  if (clients.includes('macos')) surfaces.push('macos');
  if (clients.includes('tvos')) surfaces.push('tvos');
  if (clients.some(id => DESKTOP_CLIENTS.includes(id))) surfaces.push('desktop');
  return surfaces.length ? surfaces : ['api'];
}

export function applyShip(config: PromptConfig): void {
  setPath(config, 'ui.surfaces', surfacesFromClients(shipClients(config)));
}

function clientsFromSurfaces(surfaces: string[], webClient: string): string[] {
  const clients: string[] = [];
  if (surfaces.includes('web') || surfaces.includes('cli')) clients.push(webClient);
  if (surfaces.includes('ios')) clients.push('ios');
  if (surfaces.includes('macos')) clients.push('macos');
  return clients;
}

function migrateShip(config: PromptConfig, incoming: PromptConfig): void {
  const hadClients = Array.isArray(getPath(incoming, 'ship.clients'));
  if (!hadClients && typeof getPath(incoming, 'target.kind') === 'string') {
    const kind = asString(getPath(incoming, 'target.kind'));
    const surfaces = asList(getPath(config, 'ui.surfaces'));
    const backend = asString(getPath(config, 'stack.backend'));
    if (kind === 'local') {
      setPath(config, 'ship.clients', clientsFromSurfaces(surfaces, 'local_web'));
      setPath(config, 'ship.server', 'local');
    } else if (kind === 'vercel') {
      setPath(config, 'ship.clients', ['vercel_web']);
      setPath(config, 'ship.server', 'vercel');
    } else if (kind === 'app_store') {
      const platform = asString(getPath(config, 'target.app_store.platform'));
      const clients = platform === 'macos' ? ['macos'] : platform === 'universal' ? ['ios', 'macos'] : ['ios'];
      setPath(config, 'ship.clients', clients);
      setPath(config, 'ship.server', backend && backend !== 'none' ? 'local' : 'none');
    } else if (kind === 'aws' || kind === 'systemd' || kind === 'container') {
      setPath(config, 'ship.clients', clientsFromSurfaces(surfaces, 'local_web'));
      setPath(config, 'ship.server', kind);
    }
    if (getPath(incoming, 'stack.match_intent') === undefined) setPath(config, 'stack.match_intent', false);
  }
  if (asString(getPath(config, 'target.app_store.distribution')) === 'testflight') {
    setPath(config, 'target.app_store.distribution', 'app_store_connect');
  }
  if (getPath(incoming, 'target.app_store.macos_distribution') === undefined && asString(getPath(incoming, 'target.app_store.distribution')) === 'direct_notarized') {
    setPath(config, 'target.app_store.macos_distribution', 'direct_notarized');
  }
  applyShip(config);
}

export function languages(config: PromptConfig): string[] {
  const found: string[] = [];
  if (matchIntent(config)) {
    const clients = shipClients(config);
    if (shipServer(config) !== 'none') found.push('python');
    if (clients.some(id => WEB_CLIENTS.includes(id) || DESKTOP_CLIENTS.includes(id)) || macUsesTauri(clients)) found.push('typescript');
    if (clients.some(id => id === 'ios' || id === 'ipados' || id === 'tvos') || (clients.includes('macos') && !macUsesTauri(clients))) found.push('swift');
    return found;
  }
  if (asString(getPath(config, 'stack.backend')) === 'python') found.push('python');
  if (asString(getPath(config, 'stack.backend')) === 'node' || WEB_FRONTENDS.includes(asString(getPath(config, 'stack.frontend')))) found.push('typescript');
  if (asString(getPath(config, 'stack.frontend')) === 'swiftui') found.push('swift');
  return found;
}

export function hasHttpApi(config: PromptConfig): boolean {
  if (matchIntent(config)) return shipServer(config) !== 'none';
  return asString(getPath(config, 'stack.backend')) !== 'none' || asString(getPath(config, 'stack.frontend')) === 'nextjs' || asList(getPath(config, 'ui.surfaces')).includes('api');
}

export function hasVisualUi(config: PromptConfig): boolean {
  return asList(getPath(config, 'ui.surfaces')).some(item => VISUAL_SURFACES.has(item));
}

export function hasWebUi(config: PromptConfig): boolean {
  return asList(getPath(config, 'ui.surfaces')).includes('web');
}

export function unitFrameworks(config: PromptConfig): string[] {
  const unit = asString(getPath(config, 'quality.unit'));
  const map = (promptOptions.unitByLanguage ?? {}) as Record<string, string>;
  if (unit === 'auto') return languages(config).map(lang => map[lang]).filter(Boolean);
  return unit === 'none' || !unit ? [] : [unit];
}

export function linters(config: PromptConfig): string[] {
  const lint = asString(getPath(config, 'quality.lint'));
  const map = (promptOptions.lintByLanguage ?? {}) as Record<string, string>;
  if (lint === 'auto') return languages(config).map(lang => map[lang]).filter(Boolean);
  return lint === 'none' || !lint ? [] : [lint];
}

export function summaries(config: PromptConfig): Record<string, string> {
  const providers = asList(getPath(config, 'auth.providers')).map(id => labelOf('authProviders', id));
  let access = providers.length <= 2 ? providers.join(', ') : `${providers.length} providers`;
  const personaCount = asList(getPath(config, 'personas.presets')).length + (Array.isArray(getPath(config, 'personas.custom')) ? (getPath(config, 'personas.custom') as Json[]).length : 0);
  if (personaCount && asList(getPath(config, 'auth.providers')).join() !== 'none') {
    access += ` · ${personaCount} persona${personaCount > 1 ? 's' : ''}`;
  }
  const theme = themeById(asString(getPath(config, 'ui.theme')));
  const interfaceLabel = hasVisualUi(config) ? theme.label : asList(getPath(config, 'ui.surfaces')).map(id => labelOf('surfaces', id)).join(', ');
  const clients = shipClients(config).map(id => labelOf('clients', id));
  const server = labelOf('servers', shipServer(config));
  const buildParts = matchIntent(config)
    ? []
    : [['backends', asString(getPath(config, 'stack.backend'))], ['frontends', asString(getPath(config, 'stack.frontend'))]]
      .filter(([, value]) => value !== 'none')
      .map(([name, value]) => labelOf(name, value));
  let data = labelOf('dataStores', asString(getPath(config, 'data.store')));
  if (asString(getPath(config, 'data.cache')) !== 'none') data += ` + ${labelOf('caches', asString(getPath(config, 'data.cache')))}`;
  const checks = unitFrameworks(config).map(id => labelOf('unitTests', id));
  if (hasWebUi(config) && asString(getPath(config, 'quality.browser')) !== 'none') checks.push(labelOf('browserTests', asString(getPath(config, 'quality.browser'))));
  const envVars = getPath(config, 'env.vars');
  return {
    model: asString(getPath(config, 'model.model_id')) || 'none',
    scm: labelOf('scmProviders', asString(getPath(config, 'scm.provider'))) + (asBool(getPath(config, 'scm.ci')) && asString(getPath(config, 'scm.provider')) !== 'local' ? ' + CI' : ''),
    auth: access,
    ui: interfaceLabel,
    data,
    quality: checks.join(' + ') || 'none',
    ship: `${[...buildParts, clients.join(', ') || 'none', server].filter(Boolean).join(' · ')}`,
    integrations: asList(getPath(config, 'stack.integrations')).map(id => labelOf('integrations', id)).join(', ') || 'none',
    dns: asString(getPath(config, 'stack.domain_name')).trim() || asString(getPath(config, 'target.aws.domain')).trim() || 'none',
    logs: asList(getPath(config, 'logs.destinations')).map(id => labelOf('logDestinations', id)).join(', ') || 'none',
    docs: `${asList(getPath(config, 'docs.files')).length} files`,
    env: Array.isArray(envVars) && envVars.length ? `${envVars.length} vars` : 'none',
  };
}
