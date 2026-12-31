import { repoRequestHeaders } from './hostTokens.ts';
import { skillSlug } from './share.ts';
import { skillByteLimit, skillFileLimit, validSkillRelative, validSkillSegment, type SkillFile } from './skillFiles.ts';

export type SkillSource =
  | { kind: 'github'; owner: string; repo: string; ref: string; path: string }
  | { kind: 'gitlab'; origin: string; project: string; ref: string; path: string }
  | { kind: 'raw'; url: string };

export type InstalledSkill = { name: string; files: SkillFile[] };

export class SkillInstallError extends Error {}

function fail(message: string): never {
  throw new SkillInstallError(message);
}

function cleanPath(path: string): string {
  return path.replace(/^\/+|\/+$/g, '');
}

function parentOf(path: string): string {
  const parts = cleanPath(path).split('/').filter(Boolean);
  parts.pop();
  return parts.join('/');
}

/** GitHub, GitLab, raw GitHub, or a direct SKILL.md address. */
export function parseSkillURL(raw: string): SkillSource {
  const text = raw.trim();
  let url: URL;
  try { url = new URL(text); } catch { fail('Enter a skill URL.'); }
  if (url.protocol !== 'https:' && url.protocol !== 'http:') fail('The skill URL must be http or https.');
  const host = url.hostname.toLowerCase();
  const parts = url.pathname.split('/').filter(Boolean).map(part => decodeURIComponent(part));

  if (host === 'github.com' || host === 'www.github.com') {
    if (parts.length < 2) fail('That GitHub address does not name a repository.');
    const owner = parts[0], repo = parts[1].replace(/\.git$/i, '');
    if (parts[2] === 'tree' || parts[2] === 'blob') {
      const ref = parts[3] ?? '';
      if (!ref) fail('That GitHub address is missing a branch.');
      let path = parts.slice(4).join('/');
      if (parts[2] === 'blob') {
        if (!path) fail('That GitHub file address is empty.');
        path = /(?:^|\/)SKILL\.md$/i.test(path) ? parentOf(path) : parentOf(path);
      }
      return { kind: 'github', owner, repo, ref, path };
    }
    return { kind: 'github', owner, repo, ref: '', path: '' };
  }

  if (host === 'raw.githubusercontent.com') {
    if (parts.length < 4) fail('That raw GitHub address is incomplete.');
    const path = parts.slice(3).join('/');
    const folder = /(?:^|\/)SKILL\.md$/i.test(path) ? parentOf(path) : parentOf(path);
    return { kind: 'github', owner: parts[0], repo: parts[1], ref: parts[2], path: folder };
  }

  const dash = parts.indexOf('-');
  if (dash >= 2 && (parts[dash + 1] === 'tree' || parts[dash + 1] === 'blob' || parts[dash + 1] === 'raw')) {
    const project = parts.slice(0, dash).join('/');
    const ref = parts[dash + 2] ?? '';
    if (!ref) fail('That GitLab address is missing a branch.');
    let path = parts.slice(dash + 3).join('/');
    if (parts[dash + 1] !== 'tree') path = parentOf(path);
    return { kind: 'gitlab', origin: url.origin, project, ref, path };
  }
  if (host === 'gitlab.com' && parts.length >= 2 && !parts.includes('-')) {
    return { kind: 'gitlab', origin: url.origin, project: parts.join('/'), ref: '', path: '' };
  }

  if (/\/SKILL\.md$/i.test(url.pathname) || url.pathname.toLowerCase().endsWith('skill.md')) {
    return { kind: 'raw', url: url.toString() };
  }
  fail('Paste a GitHub or GitLab skill folder, or a SKILL.md address.');
}

function asRecord(value: unknown): Record<string, unknown> | null {
  return value && typeof value === 'object' && !Array.isArray(value) ? value as Record<string, unknown> : null;
}

function decodeBase64(content: string): Uint8Array {
  const raw = atob(content.replace(/\s+/g, ''));
  const bytes = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) bytes[i] = raw.charCodeAt(i);
  return bytes;
}

function textOrBinary(bytes: Uint8Array): string {
  try {
    return new TextDecoder('utf-8', { fatal: true }).decode(bytes);
  } catch {
    let binary = '';
    for (const byte of bytes) binary += String.fromCharCode(byte);
    return `dear-skill-binary:\n${btoa(binary)}`;
  }
}

async function readJSON(fetchImpl: typeof fetch, url: string): Promise<unknown> {
  const response = await fetchImpl(url, { headers: repoRequestHeaders(url, { Accept: 'application/vnd.github+json' }) });
  if (response.status === 404) fail('That skill address was not found.');
  if (response.status === 403) fail('GitHub refused that request. Try again in a minute.');
  if (!response.ok) fail('The skill could not be downloaded.');
  return response.json();
}

async function readBytes(fetchImpl: typeof fetch, url: string): Promise<Uint8Array> {
  const response = await fetchImpl(url, { headers: repoRequestHeaders(url) });
  if (!response.ok) fail('A file in that skill could not be downloaded.');
  return new Uint8Array(await response.arrayBuffer());
}

type Listed = { name: string; path: string; directory: boolean; size: number; download: string };

function githubListed(value: unknown): Listed[] {
  if (!Array.isArray(value)) fail('GitHub did not return a folder listing.');
  return value.flatMap(item => {
    const row = asRecord(item);
    if (!row || typeof row.name !== 'string' || typeof row.path !== 'string' || typeof row.type !== 'string') return [];
    if (!validSkillSegment(row.name)) return [];
    return [{
      name: row.name,
      path: row.path,
      directory: row.type === 'dir',
      size: typeof row.size === 'number' ? row.size : 0,
      download: typeof row.download_url === 'string' ? row.download_url : '',
    }];
  });
}

function gitlabListed(value: unknown, root: string): Listed[] {
  if (!Array.isArray(value)) fail('GitLab did not return a folder listing.');
  return value.flatMap(item => {
    const row = asRecord(item);
    if (!row || typeof row.name !== 'string' || typeof row.path !== 'string' || typeof row.type !== 'string') return [];
    if (!validSkillSegment(row.name)) return [];
    const path = row.path;
    return [{
      name: row.name,
      path,
      directory: row.type === 'tree',
      size: 0,
      download: '',
    }];
  });
}

async function githubFolder(fetchImpl: typeof fetch, source: Extract<SkillSource, { kind: 'github' }>, path: string): Promise<Listed[]> {
  const encoded = path.split('/').filter(Boolean).map(encodeURIComponent).join('/');
  const ref = source.ref ? `?ref=${encodeURIComponent(source.ref)}` : '';
  const url = encoded
    ? `https://api.github.com/repos/${encodeURIComponent(source.owner)}/${encodeURIComponent(source.repo)}/contents/${encoded}${ref}`
    : `https://api.github.com/repos/${encodeURIComponent(source.owner)}/${encodeURIComponent(source.repo)}/contents${ref}`;
  const value = await readJSON(fetchImpl, url);
  if (Array.isArray(value)) return githubListed(value);
  const row = asRecord(value);
  if (row && row.type === 'file' && typeof row.path === 'string') {
    return [{ name: String(row.name ?? ''), path: row.path, directory: false, size: typeof row.size === 'number' ? row.size : 0, download: typeof row.download_url === 'string' ? row.download_url : '' }];
  }
  fail('GitHub did not return a folder listing.');
}

async function gitlabFolder(fetchImpl: typeof fetch, source: Extract<SkillSource, { kind: 'gitlab' }>, path: string): Promise<Listed[]> {
  const found: Listed[] = [];
  for (let page = 1; page <= 20; page++) {
    const query = new URLSearchParams({ per_page: '100', page: String(page) });
    if (path) query.set('path', path);
    if (source.ref) query.set('ref', source.ref);
    const url = `${source.origin}/api/v4/projects/${encodeURIComponent(source.project)}/repository/tree?${query}`;
    const response = await fetchImpl(url, { headers: repoRequestHeaders(url) });
    if (response.status === 404) fail('That skill address was not found.');
    if (!response.ok) fail('The skill could not be downloaded.');
    const value = await response.json();
    const batch = gitlabListed(value, path);
    found.push(...batch);
    if (batch.length < 100) break;
  }
  return found;
}

async function collectGitHub(fetchImpl: typeof fetch, source: Extract<SkillSource, { kind: 'github' }>, path: string, prefix: string, files: SkillFile[], bytes: { total: number }): Promise<void> {
  const listed = await githubFolder(fetchImpl, source, path);
  for (const item of listed) {
    if (item.directory) {
      await collectGitHub(fetchImpl, source, item.path, prefix ? `${prefix}/${item.name}` : item.name, files, bytes);
      continue;
    }
    const relative = prefix ? `${prefix}/${item.name}` : item.name;
    if (!validSkillRelative(relative)) continue;
    if (item.size > skillByteLimit) fail('A file in that skill is too large.');
    let body: string;
    if (item.download) body = textOrBinary(await readBytes(fetchImpl, item.download));
    else {
      const encoded = item.path.split('/').map(encodeURIComponent).join('/');
      const ref = source.ref ? `?ref=${encodeURIComponent(source.ref)}` : '';
      const value = asRecord(await readJSON(fetchImpl, `https://api.github.com/repos/${encodeURIComponent(source.owner)}/${encodeURIComponent(source.repo)}/contents/${encoded}${ref}`));
      if (!value || value.encoding !== 'base64' || typeof value.content !== 'string') fail('GitHub did not return that file.');
      body = textOrBinary(decodeBase64(value.content));
    }
    bytes.total += body.length;
    files.push({ relative, body });
    if (files.length > skillFileLimit || bytes.total > skillByteLimit) fail('That skill is too large to install.');
  }
}

async function collectGitLab(fetchImpl: typeof fetch, source: Extract<SkillSource, { kind: 'gitlab' }>, path: string, prefix: string, files: SkillFile[], bytes: { total: number }): Promise<void> {
  const listed = await gitlabFolder(fetchImpl, source, path);
  for (const item of listed) {
    if (item.directory) {
      await collectGitLab(fetchImpl, source, item.path, prefix ? `${prefix}/${item.name}` : item.name, files, bytes);
      continue;
    }
    const relative = prefix ? `${prefix}/${item.name}` : item.name;
    if (!validSkillRelative(relative)) continue;
    const query = source.ref ? `?ref=${encodeURIComponent(source.ref)}` : '';
    const url = `${source.origin}/api/v4/projects/${encodeURIComponent(source.project)}/repository/files/${encodeURIComponent(item.path)}/raw${query}`;
    const body = textOrBinary(await readBytes(fetchImpl, url));
    bytes.total += body.length;
    files.push({ relative, body });
    if (files.length > skillFileLimit || bytes.total > skillByteLimit) fail('That skill is too large to install.');
  }
}

function skillNameFrom(files: SkillFile[], fallback: string): string {
  const skill = files.find(file => file.relative === 'SKILL.md');
  if (!skill) fail('That address does not contain a SKILL.md file.');
  const named = /^name:\s*["']?([A-Za-z0-9][A-Za-z0-9_-]*)/m.exec(skill.body)?.[1] ?? '';
  if (named && /^[A-Za-z0-9][A-Za-z0-9_-]*$/.test(named)) return named;
  const slug = skillSlug(fallback.replace(/-/g, '_'));
  if (!slug) fail('That skill does not have a usable name.');
  return slug;
}

async function resolveGitHubPath(fetchImpl: typeof fetch, source: Extract<SkillSource, { kind: 'github' }>): Promise<string> {
  const listed = await githubFolder(fetchImpl, source, source.path);
  if (listed.some(item => !item.directory && item.name === 'SKILL.md')) return source.path;
  const nested = listed.filter(item => item.directory);
  const hits: string[] = [];
  for (const dir of nested) {
    const inner = await githubFolder(fetchImpl, source, dir.path);
    if (inner.some(item => !item.directory && item.name === 'SKILL.md')) hits.push(dir.path);
  }
  if (hits.length === 1) return hits[0];
  if (hits.length > 1) fail('That address has more than one skill. Paste the folder of the skill to install.');
  fail('That address does not contain a SKILL.md file.');
}

async function resolveGitLabPath(fetchImpl: typeof fetch, source: Extract<SkillSource, { kind: 'gitlab' }>): Promise<string> {
  const listed = await gitlabFolder(fetchImpl, source, source.path);
  if (listed.some(item => !item.directory && item.name === 'SKILL.md')) return source.path;
  const hits: string[] = [];
  for (const dir of listed.filter(item => item.directory)) {
    const inner = await gitlabFolder(fetchImpl, source, dir.path);
    if (inner.some(item => !item.directory && item.name === 'SKILL.md')) hits.push(dir.path);
  }
  if (hits.length === 1) return hits[0];
  if (hits.length > 1) fail('That address has more than one skill. Paste the folder of the skill to install.');
  fail('That address does not contain a SKILL.md file.');
}

/** Download one skill folder and keep SKILL.md plus its companion files. */
export async function installSkillFromURL(raw: string, fetchImpl: typeof fetch = fetch): Promise<InstalledSkill> {
  const source = parseSkillURL(raw);
  if (source.kind === 'raw') {
    const body = textOrBinary(await readBytes(fetchImpl, source.url));
    const name = skillNameFrom([{ relative: 'SKILL.md', body }], 'skill');
    return { name, files: [{ relative: 'SKILL.md', body }] };
  }
  const files: SkillFile[] = [];
  const bytes = { total: 0 };
  if (source.kind === 'github') {
    const path = await resolveGitHubPath(fetchImpl, source);
    await collectGitHub(fetchImpl, source, path, '', files, bytes);
    const fallback = path.split('/').filter(Boolean).pop() || source.repo;
    return { name: skillNameFrom(files, fallback), files };
  }
  const path = await resolveGitLabPath(fetchImpl, source);
  await collectGitLab(fetchImpl, source, path, '', files, bytes);
  const fallback = path.split('/').filter(Boolean).pop() || source.project.split('/').pop() || 'skill';
  return { name: skillNameFrom(files, fallback), files };
}
