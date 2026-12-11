// Personal access tokens for the web app. They stay in this browser, like the Mac Keychain copy,
// and are never written into a note or the synced appearance.

type Saved = { github: string; gitlab: Record<string, string> };
type Jar = Pick<Storage, 'getItem' | 'setItem'>;

const storageKey = 'dear.host-tokens';
const listeners = new Set<() => void>();

export function normalizeOrigin(value: string): string {
  let host = value.trim();
  if (!host) return 'https://gitlab.com';
  if (!host.includes('://')) host = `https://${host}`;
  while (host.endsWith('/')) host = host.slice(0, -1);
  try {
    const url = new URL(host);
    if (url.protocol !== 'https:' || !url.hostname) return 'https://gitlab.com';
    return url.origin;
  } catch {
    return 'https://gitlab.com';
  }
}

function browserJar(): Jar | null {
  try { return globalThis.localStorage ?? null; }
  catch { return null; }
}

function read(jar: Jar | null = browserJar()): Saved {
  const empty = { github: '', gitlab: {} as Record<string, string> };
  if (!jar) return empty;
  try {
    const parsed = JSON.parse(jar.getItem(storageKey) ?? '') as { github?: unknown; gitlab?: unknown };
    const gitlab: Record<string, string> = {};
    if (parsed.gitlab && typeof parsed.gitlab === 'object') {
      for (const [origin, token] of Object.entries(parsed.gitlab)) {
        if (typeof token === 'string' && token.trim()) gitlab[normalizeOrigin(origin)] = token.trim();
      }
    }
    return { github: typeof parsed.github === 'string' ? parsed.github.trim() : '', gitlab };
  } catch {
    return empty;
  }
}

function write(saved: Saved, jar: Jar | null = browserJar()) {
  jar?.setItem(storageKey, JSON.stringify(saved));
  listeners.forEach(listener => listener());
}

export function subscribeHostTokens(listener: () => void): () => void {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}

export function hasHostToken(kind: 'github' | 'gitlab', origin = 'https://gitlab.com'): boolean {
  const saved = read();
  return kind === 'github' ? !!saved.github : !!saved.gitlab[normalizeOrigin(origin)];
}

export function saveHostToken(kind: 'github' | 'gitlab', token: string, origin = 'https://gitlab.com') {
  const saved = read();
  const value = token.trim();
  if (kind === 'github') saved.github = value;
  else {
    const host = normalizeOrigin(origin);
    if (value) saved.gitlab[host] = value;
    else delete saved.gitlab[host];
  }
  write(saved);
}

export function tokenForURL(url: string): string {
  let parsed: URL;
  try { parsed = new URL(url); }
  catch { return ''; }
  const saved = read();
  if (parsed.hostname === 'api.github.com') return saved.github;
  if (parsed.pathname.startsWith('/api/v4/')) return saved.gitlab[parsed.origin] ?? '';
  return '';
}

/** Headers that match the Mac client: GitHub Bearer plus the API version, GitLab PRIVATE-TOKEN. */
export function repoRequestHeaders(url: string, extra: Record<string, string> = {}, token = tokenForURL(url)): Record<string, string> {
  const headers = { ...extra };
  let parsed: URL;
  try { parsed = new URL(url); }
  catch { return headers; }
  if (parsed.hostname === 'api.github.com') {
    if (!headers.Accept) headers.Accept = 'application/vnd.github+json';
    if (token) {
      headers.Authorization = `Bearer ${token}`;
      headers['X-GitHub-Api-Version'] = '2022-11-28';
    }
    return headers;
  }
  if (token && parsed.pathname.startsWith('/api/v4/')) headers['PRIVATE-TOKEN'] = token;
  return headers;
}

export async function checkHostToken(kind: 'github' | 'gitlab', token: string, origin = 'https://gitlab.com'): Promise<string> {
  const trimmed = token.trim();
  if (!trimmed) throw new Error('Paste a token first.');
  const url = kind === 'github' ? 'https://api.github.com/user' : `${normalizeOrigin(origin)}/api/v4/user`;
  const headers: Record<string, string> = kind === 'github'
    ? { Accept: 'application/vnd.github+json', Authorization: `Bearer ${trimmed}`, 'X-GitHub-Api-Version': '2022-11-28' }
    : { 'PRIVATE-TOKEN': trimmed };
  let response: Response;
  try { response = await fetch(url, { headers }); }
  catch { throw new Error(kind === 'github' ? 'GitHub did not respond.' : 'GitLab did not respond.'); }
  if (response.status === 401 || response.status === 403) throw new Error('The token was rejected.');
  if (!response.ok) throw new Error('The token was rejected.');
  const body = await response.json() as unknown;
  if (!body || typeof body !== 'object') throw new Error(kind === 'github' ? 'Unexpected reply from GitHub.' : 'Unexpected reply from GitLab.');
  const name = kind === 'github' ? (body as { login?: unknown }).login : (body as { username?: unknown }).username;
  if (typeof name !== 'string' || !name) throw new Error(kind === 'github' ? 'Unexpected reply from GitHub.' : 'Unexpected reply from GitLab.');
  return name;
}
