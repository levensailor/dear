// Personal access tokens for GitHub, GitLab, and Readwise. This browser keeps a copy. The same tokens also
// live in a private iCloud record so a token saved on the Mac, iPhone, or web app works on the others.
// They are never written into a note.

export type TokenSlot = { token: string; modified: number };
export type HostTokenBook = { github?: TokenSlot; gitlab: Record<string, TokenSlot>; readwise?: TokenSlot };
export type TokenKind = 'github' | 'gitlab' | 'readwise';
type Jar = Pick<Storage, 'getItem' | 'setItem'>;

const emptyBook = (): HostTokenBook => ({ gitlab: {} });

function slot(token: unknown, modified: unknown): TokenSlot | undefined {
  const value = typeof token === 'string' ? token.trim() : '';
  const when = typeof modified === 'number' && Number.isFinite(modified) && modified >= 0 ? modified : 0;
  if (!value && when <= 0) return;
  return { token: value, modified: when };
}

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

function readSlot(value: unknown): TokenSlot | undefined {
  if (typeof value === 'string') return slot(value, 0);
  if (!value || typeof value !== 'object') return;
  const row = value as { token?: unknown; modified?: unknown };
  return slot(row.token, row.modified);
}

export function hostTokenBook(jar: Jar | null = browserJar()): HostTokenBook {
  const book = emptyBook();
  if (!jar) return book;
  try {
    const parsed = JSON.parse(jar.getItem(storageKey) ?? '') as { github?: unknown; gitlab?: unknown; readwise?: unknown };
    const github = readSlot(parsed.github);
    if (github) book.github = github;
    const readwise = readSlot(parsed.readwise);
    if (readwise) book.readwise = readwise;
    if (parsed.gitlab && typeof parsed.gitlab === 'object') {
      for (const [origin, token] of Object.entries(parsed.gitlab)) {
        const entry = readSlot(token);
        if (entry) book.gitlab[normalizeOrigin(origin)] = entry;
      }
    }
  } catch { /* an unreadable copy is treated as no tokens */ }
  return book;
}

function write(book: HostTokenBook, jar: Jar | null = browserJar()) {
  const previous = jar?.getItem(storageKey);
  const next = JSON.stringify(book);
  if (previous === next) return;
  jar?.setItem(storageKey, next);
  listeners.forEach(listener => listener());
}

export function replaceHostTokenBook(book: HostTokenBook, jar: Jar | null = browserJar()) {
  write(book, jar);
}

export function subscribeHostTokens(listener: () => void): () => void {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}

export function hasHostToken(kind: TokenKind, origin = 'https://gitlab.com'): boolean {
  return !!savedToken(kind, origin);
}

export function savedToken(kind: TokenKind, origin = 'https://gitlab.com'): string {
  const saved = hostTokenBook();
  if (kind === 'readwise') return saved.readwise?.token ?? '';
  return (kind === 'github' ? saved.github?.token : saved.gitlab[normalizeOrigin(origin)]?.token) ?? '';
}

export function gitlabTokenOrigins(): string[] {
  return Object.entries(hostTokenBook().gitlab).filter(([, entry]) => entry.token).map(([origin]) => origin);
}

export function saveHostToken(kind: TokenKind, token: string, origin = 'https://gitlab.com', modified = Date.now()) {
  const saved = hostTokenBook();
  const entry = { token: token.trim(), modified };
  if (kind === 'github') saved.github = entry;
  else if (kind === 'readwise') saved.readwise = entry;
  else saved.gitlab[normalizeOrigin(origin)] = entry;
  write(saved);
}

export function tokenForURL(url: string): string {
  let parsed: URL;
  try { parsed = new URL(url); }
  catch { return ''; }
  const saved = hostTokenBook();
  if (parsed.hostname === 'api.github.com') return saved.github?.token ?? '';
  if (parsed.pathname.startsWith('/api/v4/')) return saved.gitlab[parsed.origin]?.token ?? '';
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
