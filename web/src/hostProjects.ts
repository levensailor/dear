// The project list the Mac asks GitHub and GitLab for. The same query, so a token saved on any
// app shows the same repositories here.

import { isTrashed, repoFromNote, type Note } from './library.ts';
import { normalizeOrigin, repoRequestHeaders } from './hostTokens.ts';
import { chosenProjects, type SelectionEntry } from './repoSelection.ts';

export type RemoteProject = {
  id: string;
  name: string;
  fullName: string;
  url: string;
  detail: string;
  host: 'github' | 'gitlab';
  language?: string;
  stars: number;
  forks: number;
  visibility: string;
  homepage: string;
  namespace: string;
  role: string;
  issues: number;
  mergeRequests: number;
  pipeline: string;
  created: string;
  /** GitHub owner login or GitLab namespace path, for telling personal repositories apart. */
  owner?: string;
  /** GitHub `User` or `Organization`, GitLab `user` or `group`, lowercased. */
  ownerKind?: string;
  fork?: boolean;
  archived?: boolean;
};

function asNumber(value: unknown): number {
  return typeof value === 'number' && Number.isFinite(value) ? Math.trunc(value) : 0;
}

function asText(value: unknown): string {
  return typeof value === 'string' ? value : '';
}

function createdStamp(value: unknown): string {
  if (typeof value !== 'string' || !value) return '';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '';
  return date.toISOString().replace(/\.\d{3}Z$/, 'Z');
}

function jsonString(value: string): string {
  let out = '"';
  for (const char of value) {
    if (char === '\\') out += '\\\\';
    else if (char === '"') out += '\\"';
    else if (char === '\n' || char === '\r') out += ' ';
    else if (char === '<') out += '\\u003c';
    else if (char === '>') out += '\\u003e';
    else out += char;
  }
  return `${out}"`;
}

function gitlabRole(project: Record<string, unknown>): string {
  const permissions = project.permissions;
  if (!permissions || typeof permissions !== 'object') return '';
  const level = (key: string) => {
    const access = (permissions as Record<string, unknown>)[key];
    if (!access || typeof access !== 'object') return 0;
    return asNumber((access as Record<string, unknown>).access_level);
  };
  switch (Math.max(level('project_access'), level('group_access'))) {
    case 50: return 'Owner';
    case 40: return 'Maintainer';
    case 30: return 'Developer';
    case 20: return 'Reporter';
    case 10: return 'Guest';
    default: return '';
  }
}

export function parseGitLabProject(value: unknown): RemoteProject | undefined {
  if (!value || typeof value !== 'object') return;
  const row = value as Record<string, unknown>;
  const id = asNumber(row.id);
  const name = asText(row.path) || asText(row.name);
  const url = asText(row.web_url);
  if (!id || !name || !url) return;
  const namespace = row.namespace && typeof row.namespace === 'object' ? row.namespace as Record<string, unknown> : {};
  const namespaceName = asText(namespace.name).trim() || asText(namespace.path);
  return {
    id: String(id),
    name,
    fullName: asText(row.path_with_namespace) || name,
    url,
    detail: asText(row.description),
    host: 'gitlab',
    stars: asNumber(row.star_count),
    forks: asNumber(row.forks_count),
    visibility: asText(row.visibility) || 'private',
    homepage: '',
    namespace: namespaceName,
    role: gitlabRole(row),
    issues: asNumber(row.open_issues_count),
    mergeRequests: 0,
    pipeline: '',
    created: createdStamp(row.created_at),
    owner: asText(namespace.path),
    ownerKind: asText(namespace.kind).toLowerCase(),
    fork: !!row.forked_from_project && typeof row.forked_from_project === 'object',
    archived: row.archived === true,
  };
}

export function parseGitHubRepo(value: unknown): RemoteProject | undefined {
  if (!value || typeof value !== 'object') return;
  const row = value as Record<string, unknown>;
  const id = asNumber(row.id);
  const name = asText(row.name);
  const url = asText(row.html_url);
  if (!id || !name || !url) return;
  const visibility = asText(row.visibility) || (row.private === true ? 'private' : 'public');
  const owner = row.owner && typeof row.owner === 'object' ? row.owner as Record<string, unknown> : {};
  return {
    id: String(id),
    name,
    fullName: asText(row.full_name) || name,
    url,
    detail: asText(row.description),
    host: 'github',
    language: asText(row.language) || undefined,
    stars: asNumber(row.stargazers_count),
    forks: asNumber(row.forks_count),
    visibility,
    homepage: asText(row.homepage).trim(),
    namespace: '',
    role: '',
    issues: 0,
    mergeRequests: 0,
    pipeline: '',
    created: '',
    owner: asText(owner.login),
    ownerKind: asText(owner.type).toLowerCase(),
    fork: row.fork === true,
    archived: row.archived === true,
  };
}

async function readJSON(url: string): Promise<{ ok: boolean; status: number; body: unknown; total: number }> {
  let response: Response;
  try { response = await fetch(url, { headers: repoRequestHeaders(url) }); }
  catch { throw new Error('The host did not respond.'); }
  if (response.status === 401 || response.status === 403) throw new Error('The token was rejected.');
  if (!response.ok) throw new Error('The host did not return the repository list.');
  const body = await response.json() as unknown;
  const total = Number(response.headers.get('X-Total'));
  return { ok: true, status: response.status, body, total: Number.isFinite(total) ? total : -1 };
}

export async function listGitLabProjects(origin: string): Promise<RemoteProject[]> {
  const projects: RemoteProject[] = [];
  for (let page = 1; page <= 50; page++) {
    const url = `${origin}/api/v4/projects?membership=true&order_by=name&sort=asc&per_page=100&page=${page}`;
    const { body } = await readJSON(url);
    if (!Array.isArray(body)) throw new Error('Unexpected reply from GitLab.');
    for (const row of body) {
      const project = parseGitLabProject(row);
      if (project) projects.push(project);
    }
    if (body.length < 100) break;
  }
  for (let index = 0; index < projects.length; index += 6) {
    const batch = projects.slice(index, index + 6);
    await Promise.all(batch.map(async (project, offset) => {
      const root = `${origin}/api/v4/projects/${encodeURIComponent(project.id)}`;
      const [pipeline, requests] = await Promise.all([
        readJSON(`${root}/pipelines?per_page=1&order_by=id&sort=desc`).then(result => {
          const row = Array.isArray(result.body) ? result.body[0] as { status?: unknown } | undefined : undefined;
          return typeof row?.status === 'string' ? row.status : '';
        }).catch(() => ''),
        readJSON(`${root}/merge_requests?state=opened&per_page=1`).then(result => {
          if (result.total >= 0) return result.total;
          return Array.isArray(result.body) ? result.body.length : 0;
        }).catch(() => 0),
      ]);
      projects[index + offset] = { ...project, pipeline, mergeRequests: requests };
    }));
  }
  return projects;
}

export async function listGitHubRepos(): Promise<RemoteProject[]> {
  const repos: RemoteProject[] = [];
  for (let page = 1; page <= 50; page++) {
    const url = `https://api.github.com/user/repos?per_page=100&page=${page}&sort=full_name&affiliation=owner,collaborator,organization_member`;
    const { body } = await readJSON(url);
    if (!Array.isArray(body)) throw new Error('Unexpected reply from GitHub.');
    for (const row of body) {
      const repo = parseGitHubRepo(row);
      if (repo) repos.push(repo);
    }
    if (body.length < 100) break;
  }
  return repos;
}

/** The signed-in GitHub login or GitLab username, or empty when the host does not say. */
export async function hostAccount(host: 'github' | 'gitlab', origin = ''): Promise<string> {
  const url = host === 'github' ? 'https://api.github.com/user' : `${normalizeOrigin(origin)}/api/v4/user`;
  try {
    const { body } = await readJSON(url);
    if (!body || typeof body !== 'object') return '';
    return asText(host === 'github' ? (body as { login?: unknown }).login : (body as { username?: unknown }).username);
  } catch { return ''; }
}

/**
 * Chosen projects that do not already have a note, including one in the Trash. A shell with the same title
 * waits for its body. Without a shared choice every project counts as chosen, as on a new Mac integration.
 */
export function projectsToAdd(notes: readonly Note[], projects: readonly RemoteProject[], links: readonly { fullName: string }[] = [], selection?: SelectionEntry, account = ''): RemoteProject[] {
  const known = new Set<string>();
  const pending = new Set<string>();
  for (const link of links) if (link.fullName.includes('/')) known.add(link.fullName.toLowerCase());
  for (const note of notes) {
    if (note.repoFullName?.includes('/')) known.add(note.repoFullName.toLowerCase());
    if (note.body && !note.partial) {
      const fullName = repoFromNote(note.title, note.body).fullName;
      if (fullName) known.add(fullName.toLowerCase());
    } else pending.add(note.title.toLowerCase());
  }
  return chosenProjects(projects, selection, account).filter(project => !known.has(project.fullName.toLowerCase()) && !pending.has(project.name.toLowerCase()));
}

/** Notes whose project is missing from a completed host list. An empty list removes nothing. */
export function projectsToRemove(notes: readonly Note[], projects: readonly RemoteProject[], origin = ''): Note[] {
  if (!projects.length) return [];
  const live = new Set(projects.map(project => project.fullName.toLowerCase()));
  const host = origin.replace(/\/$/, '');
  return notes.filter(note => {
    if (note.partial || !note.body || isTrashed(note)) return false;
    const stamp = repoFromNote(note.title, note.body);
    if (host && stamp.origin && stamp.origin.replace(/\/$/, '') !== host) return false;
    return stamp.fullName.includes('/') && !live.has(stamp.fullName.toLowerCase());
  });
}

export function repoNoteBody(project: RemoteProject): string {
  let fields = `"fullName":${jsonString(project.fullName)},"language":${jsonString(project.language ?? '')},"stars":${project.stars},"forks":${project.forks},"visibility":${jsonString(project.visibility)},"homepage":${jsonString(project.homepage)}`;
  if (project.host === 'gitlab') {
    fields += `,"host":"gitlab","namespace":${jsonString(project.namespace)},"role":${jsonString(project.role)},"issues":${project.issues},"mergeRequests":${project.mergeRequests},"pipeline":${jsonString(project.pipeline)},"created":${jsonString(project.created)}`;
  }
  const detail = project.detail ? `> ${project.detail.replace(/\r?\n/g, ' ')}\n\n` : '';
  return `# ${project.name}\n\n<${project.url}>\n\n${detail}## Ideas\n\n\n## In progress\n\n\n## Next\n\n<!-- dear-repo {${fields}} -->\n`;
}

const repoNamespace = '9b1c2d3e-4f50-4617-8899-aabbccddeeff';

function uuidBytes(id: string): Uint8Array {
  const hex = id.replace(/-/g, '');
  const bytes = new Uint8Array(16);
  for (let i = 0; i < 16; i++) bytes[i] = Number.parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  return bytes;
}

/** The same CloudKit note id on every client for one repository. */
export async function repoNoteID(host: 'github' | 'gitlab', fullName: string, origin = ''): Promise<string> {
  const name = host === 'gitlab'
    ? `gitlab\0${origin.replace(/\/$/, '').toLowerCase()}\0${fullName.trim().toLowerCase()}`
    : `github\0${fullName.trim().toLowerCase()}`;
  const payload = new Uint8Array(16 + new TextEncoder().encode(name).length);
  payload.set(uuidBytes(repoNamespace));
  payload.set(new TextEncoder().encode(name), 16);
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-1', payload));
  digest[6] = (digest[6] & 0x0f) | 0x50;
  digest[8] = (digest[8] & 0x3f) | 0x80;
  const hex = [...digest.slice(0, 16)].map(byte => byte.toString(16).padStart(2, '0')).join('');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`.toUpperCase();
}

export function repoFileBase(name: string): string {
  const cleaned = name.replace(/[/\\:?*"<>|]/g, '-').replace(/^[. ]+|[. ]+$/g, '').slice(0, 60);
  return cleaned || 'Untitled';
}
