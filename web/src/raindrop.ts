// Raindrop.io bookmarks as notes. Collections are folders and raindrops are notes in a Raindrop folder.
// The Mac and iPhone port these rules in RaindropModel.swift; shared/raindrop-fixtures.json keeps them equal.
// API reference: https://developer.raindrop.io

import type { RemoteNode } from './bookmarks.ts';

export const raindropAPI = 'https://api.raindrop.io/rest/v1';
export const raindropPerPage = 50;
/** Unsorted holds raindrops with no collection. Dear keeps them at the top of the Raindrop folder. */
export const unsortedCollection = -1;
export const trashCollection = -99;
/** The poll that reads `changedBookmarksDate`. */
export const raindropPollMs = 60_000;
/** A full scan also runs this often, for collection edits that the stats date may not report. */
export const raindropReconcileMs = 30 * 60_000;
const raindropRoot = /^Raindrop(?: \d+)?$/;
const stampPattern = /^<!-- dear-raindrop (\{.*\}) -->$/;

export type RaindropCollection = { id: number; title: string; parent?: number; level?: number };
export type Highlight = { text: string; note: string };
export type Raindrop = { id: number; collection: number; title: string; link: string; excerpt: string; note: string; tags: string[]; highlights: Highlight[] };
export type RaindropFields = { title: string; url: string; tags: string[]; excerpt: string; note: string; highlights: Highlight[] };
/** Kept in the note so every device shares the remote id, the merge base, and the folder to return to. */
export type RaindropStamp = { id: string; base: string; folder: string; deleted?: boolean };

export function raindropRoots(folders: readonly string[]): string[] {
  return [...new Set(folders.map(folder => folder.split('/')[0]).filter(folder => raindropRoot.test(folder)))].sort();
}

export function isRaindropFolder(folder: string | undefined, integrationFolders: readonly string[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  return integrationFolders.includes(top) && raindropRoot.test(top);
}

export const isRaindropRoot = (name: string) => raindropRoot.test(name);

// MARK: Responses

const record = (value: unknown): Record<string, unknown> | undefined => value && typeof value === 'object' && !Array.isArray(value) ? value as Record<string, unknown> : undefined;
const text = (value: unknown) => typeof value === 'string' ? value : '';
const int = (value: unknown) => typeof value === 'number' && Number.isInteger(value) ? value : undefined;

export function readCollection(raw: unknown): RaindropCollection | undefined {
  const row = record(raw);
  const id = int(row?._id);
  if (!row || id === undefined) return;
  const parent = int(record(row.parent)?.$id);
  const level = int(record(row.access)?.level);
  return { id, title: text(row.title), ...(parent !== undefined ? { parent } : {}), ...(level !== undefined ? { level } : {}) };
}

export function readRaindrop(raw: unknown): Raindrop | undefined {
  const row = record(raw);
  const id = int(row?._id);
  if (!row || id === undefined) return;
  const tags = Array.isArray(row.tags) ? row.tags.filter((tag): tag is string => typeof tag === 'string') : [];
  const highlights = Array.isArray(row.highlights) ? row.highlights.flatMap(item => {
    const entry = record(item);
    return entry && typeof entry.text === 'string' ? [{ text: entry.text, note: text(entry.note) }] : [];
  }) : [];
  return {
    id,
    collection: int(record(row.collection)?.$id) ?? unsortedCollection,
    title: text(row.title),
    link: text(row.link),
    excerpt: text(row.excerpt),
    note: text(row.note),
    tags,
    highlights,
  };
}

/** `GET /user/stats`: the bookmark change date plus the counts of everything, Unsorted, and Trash. */
export function statsSignature(body: unknown): string {
  const row = record(body);
  const meta = record(row?.meta);
  const changed = text(meta?.changedBookmarksDate);
  const counts = new Map<number, number>();
  if (Array.isArray(row?.items)) {
    for (const item of row.items) {
      const entry = record(item);
      const id = int(entry?._id);
      const count = int(entry?.count);
      if (id !== undefined && count !== undefined) counts.set(id, count);
    }
  }
  return [changed, counts.get(0) ?? '', counts.get(unsortedCollection) ?? '', counts.get(trashCollection) ?? ''].join('|');
}

// MARK: Note body

const oneLine = (value: string) => value.replace(/\r\n?|\n/g, ' ').trim();
const block = (value: string) => value.replace(/\r\n?/g, '\n').trim();

export function cleanTitle(value: string): string {
  return oneLine(value) || 'Untitled';
}

/** A collection name as a folder name. A slash would make another folder level. */
export function folderTitle(value: string): string {
  return oneLine(value).replace(/[/\\]/g, '-') || 'Untitled';
}

/** Front matter lists split on commas, and `#` starts a comment, so those characters are dropped from a tag. */
export function cleanTag(value: string): string {
  return oneLine(value).replace(/[,[\]"'#]/g, ' ').replace(/\s+/g, ' ').trim();
}

function cleanHighlight(value: string): string {
  return oneLine(value).replace(/ — /g, ' - ');
}

export function normalizeFields(fields: RaindropFields): RaindropFields {
  const tags = [...new Set(fields.tags.map(cleanTag).filter(Boolean))].sort((a, b) => a < b ? -1 : a > b ? 1 : 0);
  return {
    title: cleanTitle(fields.title),
    url: fields.url.trim(),
    tags,
    excerpt: block(fields.excerpt),
    note: block(fields.note),
    highlights: fields.highlights.map(item => ({ text: cleanHighlight(item.text), note: cleanHighlight(item.note) })).filter(item => item.text),
  };
}

export function fieldsOf(drop: Raindrop): RaindropFields {
  return normalizeFields({ title: drop.title, url: drop.link, tags: drop.tags, excerpt: drop.excerpt, note: drop.note, highlights: drop.highlights });
}

/** Everything but the title, URL, and folder, in one string for the merge digest. */
export function raindropExtra(fields: RaindropFields): string {
  const clean = normalizeFields(fields);
  return ['rd1', clean.tags.join('\u0002'), clean.excerpt, clean.note, clean.highlights.map(item => `${item.text}\u0002${item.note}`).join('\u0003')].join('\u0001');
}

/** Folders carry no fields of their own, so every collection has the same extra. */
export const collectionExtra = 'rdc';

function jsonString(value: string): string {
  return JSON.stringify(value);
}

export function stampLine(stamp: RaindropStamp): string {
  const deleted = stamp.deleted ? ',"deleted":true' : '';
  return `<!-- dear-raindrop {"id":${jsonString(stamp.id)},"base":${jsonString(stamp.base)},"folder":${jsonString(stamp.folder)}${deleted}} -->`;
}

export function readStamp(raw: string): RaindropStamp | undefined {
  try {
    const row = record(JSON.parse(raw));
    if (!row || typeof row.id !== 'string' || typeof row.base !== 'string') return;
    return { id: row.id, base: row.base, folder: text(row.folder), ...(row.deleted === true ? { deleted: true } : {}) };
  } catch {
    return;
  }
}

export function composeRaindrop(raw: RaindropFields, stamp?: RaindropStamp): string {
  const fields = normalizeFields(raw);
  const front = fields.tags.length ? `---\ntags: [${fields.tags.join(', ')}]\n---\n\n` : '';
  const parts = [`# ${fields.title}`];
  if (fields.url) parts.push(fields.url);
  if (fields.excerpt) parts.push(fields.excerpt.split('\n').map(line => line ? `> ${line}` : '>').join('\n'));
  if (fields.note) parts.push(fields.note);
  if (fields.highlights.length) parts.push(`## Highlights\n\n${fields.highlights.map(item => item.note ? `- ${item.text} — ${item.note}` : `- ${item.text}`).join('\n')}`);
  if (stamp) parts.push(stampLine(stamp));
  return `${front}${parts.join('\n\n')}\n`;
}

export const folderMarkerBody = (stamp?: RaindropStamp) => stamp ? `# _folder\n\n${stampLine(stamp)}\n` : '# _folder\n';

function tagList(raw: string): string[] {
  const value = raw.trim();
  const inner = value.startsWith('[') && value.endsWith(']') ? value.slice(1, -1) : value;
  return inner.split(',').map(tag => tag.trim().replace(/^["']|["']$/g, '')).filter(Boolean);
}

export function parseRaindrop(body: string): { fields: RaindropFields; stamp?: RaindropStamp } {
  let rest = body.replace(/\r\n?/g, '\n');
  let tags: string[] = [];
  const front = /^---\n([\s\S]*?)\n---(?:\n|$)/.exec(rest);
  if (front) {
    const line = front[1].split('\n').find(item => /^tags:/.test(item));
    if (line) tags = tagList(line.slice(5));
    rest = rest.slice(front[0].length);
  }
  let stamp: RaindropStamp | undefined;
  const lines: string[] = [];
  for (const line of rest.split('\n')) {
    const match = stampPattern.exec(line.trim());
    if (match) { stamp ??= readStamp(match[1]); continue; }
    lines.push(line);
  }
  let index = 0;
  while (index < lines.length && !lines[index].trim()) index++;
  const title = index < lines.length ? lines[index].trim().replace(/^#+\s*/, '').trim() : '';
  const after = lines.slice(index + 1);
  let url = '';
  const urlAt = after.findIndex(line => /^https?:\/\/\S+$/i.test(line.trim()));
  if (urlAt >= 0) { url = after[urlAt].trim(); after.splice(urlAt, 1); }
  const heading = after.findIndex(line => /^##\s+highlights\s*$/i.test(line.trim()));
  const main = heading >= 0 ? after.slice(0, heading) : after;
  const listed = heading >= 0 ? after.slice(heading + 1) : [];
  let at = 0;
  while (at < main.length && !main[at].trim()) at++;
  const quote: string[] = [];
  while (at < main.length && /^\s*>/.test(main[at])) { quote.push(main[at].replace(/^\s*> ?/, '')); at++; }
  const highlights = listed.filter(line => /^\s*[-*] /.test(line)).map(line => {
    const item = line.replace(/^\s*[-*] /, '');
    const split = item.indexOf(' — ');
    return split >= 0 ? { text: item.slice(0, split).trim(), note: item.slice(split + 3).trim() } : { text: item.trim(), note: '' };
  }).filter(item => item.text);
  return {
    fields: { title, url, tags, excerpt: quote.join('\n').trim(), note: main.slice(at).join('\n').trim(), highlights },
    ...(stamp ? { stamp } : {}),
  };
}

/** The body with its stamp replaced, or added at the end. The text above it is left as written. */
export function withStamp(body: string, stamp: RaindropStamp | undefined): string {
  const lines = body.replace(/\r\n?/g, '\n').split('\n').filter(line => !stampPattern.test(line.trim()));
  while (lines.length && !lines[lines.length - 1].trim()) lines.pop();
  if (!stamp) return `${lines.join('\n')}\n`;
  return `${lines.join('\n')}\n\n${stampLine(stamp)}\n`;
}

export const hasRaindropStamp = (body: string) => body.includes('<!-- dear-raindrop ');

// MARK: Planner input

export const collectionNodeID = (id: number) => `c${id}`;
export const raindropNodeID = (id: number) => String(id);

/** Collections become folder nodes and raindrops leaf nodes, under the planner's root "0". */
export function raindropNodes(collections: readonly RaindropCollection[], drops: readonly Raindrop[]): RemoteNode[] {
  const known = new Set(collections.map(item => item.id));
  const nodes: RemoteNode[] = collections.map(item => ({
    id: collectionNodeID(item.id),
    parentId: item.parent !== undefined && known.has(item.parent) ? collectionNodeID(item.parent) : '0',
    title: folderTitle(item.title),
    unmodifiable: item.level !== undefined && item.level < 3,
    extra: collectionExtra,
  }));
  for (const drop of drops) {
    if (drop.collection === trashCollection) continue;
    const fields = fieldsOf(drop);
    nodes.push({
      id: raindropNodeID(drop.id),
      parentId: known.has(drop.collection) ? collectionNodeID(drop.collection) : '0',
      title: fields.title,
      url: fields.url,
      extra: raindropExtra(fields),
    });
  }
  return nodes;
}

/** Folder path under the Raindrop folder for each collection, the way the planner names them. */
export function collectionPaths(collections: readonly RaindropCollection[]): Map<string, number> {
  const byID = new Map(collections.map(item => [item.id, item]));
  const paths = new Map<string, number>();
  const pathOf = (item: RaindropCollection, seen: Set<number>): string => {
    const name = folderTitle(item.title);
    const parent = item.parent !== undefined ? byID.get(item.parent) : undefined;
    if (!parent || seen.has(parent.id)) return name;
    seen.add(item.id);
    return `${pathOf(parent, seen)}/${name}`;
  };
  for (const item of collections) {
    const path = pathOf(item, new Set());
    if (!paths.has(path)) paths.set(path, item.id);
  }
  return paths;
}

// MARK: Note ids

const raindropNamespace = '6f1c3c1e-9a8b-4d2e-b7a1-52a1d0c0ffee';

function uuidBytes(id: string): Uint8Array {
  const hex = id.replace(/-/g, '');
  const bytes = new Uint8Array(16);
  for (let i = 0; i < 16; i++) bytes[i] = Number.parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  return bytes;
}

/** The same note id on every client for one raindrop or collection, so two devices create one note. */
export async function raindropNoteID(remoteID: string): Promise<string> {
  const name = new TextEncoder().encode(`raindrop\0${remoteID}`);
  const payload = new Uint8Array(16 + name.length);
  payload.set(uuidBytes(raindropNamespace));
  payload.set(name, 16);
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-1', payload));
  digest[6] = (digest[6] & 0x0f) | 0x50;
  digest[8] = (digest[8] & 0x3f) | 0x80;
  const hex = [...digest.slice(0, 16)].map(byte => byte.toString(16).padStart(2, '0')).join('');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`.toUpperCase();
}

// MARK: Rate limits

type Headers = { get(name: string): string | null };

/** Raindrop allows 120 requests a minute. Dear keeps its own count below that. */
export const raindropBudget = 100;
const maxRateRetries = 5;
const maxServerRetries = 3;

function headerNumber(headers: Headers, ...names: string[]): number | undefined {
  for (const name of names) {
    const raw = headers.get(name);
    if (raw == null || raw.trim() === '') continue;
    const value = Number(raw);
    if (Number.isFinite(value)) return value;
  }
  return;
}

/** Epoch milliseconds when the window resets. A small value is read as seconds from now. */
export function resetAt(headers: Headers, now: number): number | undefined {
  const reset = headerNumber(headers, 'X-RateLimit-Reset', 'RateLimit-Reset');
  if (reset === undefined || reset < 0) return;
  return reset < 1e9 ? now + reset * 1000 : reset * 1000;
}

/** How long to wait before retrying, or undefined when the request should not be retried. */
export function retryDelay(status: number, headers: Headers, attempt: number, now: number): number | undefined {
  const backoff = Math.min(60_000, 1000 * 2 ** attempt);
  if (status === 429) {
    if (attempt >= maxRateRetries) return;
    const after = headerNumber(headers, 'Retry-After');
    if (after !== undefined && after >= 0) return Math.min(120_000, after * 1000);
    const reset = resetAt(headers, now);
    if (reset !== undefined && reset > now) return Math.min(120_000, reset - now + 250);
    return backoff;
  }
  if (status >= 500 && status <= 599) return attempt < maxServerRetries ? backoff : undefined;
  return;
}

export type Limiter = { remaining?: number; reset?: number; sent: number[] };
export const newLimiter = (): Limiter => ({ sent: [] });

/** Milliseconds to wait before the next request: the server says it is spent, or Dear's own minute is full. */
export function limiterWait(limiter: Limiter, now: number): number {
  let wait = 0;
  if (limiter.remaining !== undefined && limiter.remaining <= 1 && limiter.reset !== undefined && limiter.reset > now) wait = limiter.reset - now + 250;
  const recent = limiter.sent.filter(at => now - at < 60_000);
  if (recent.length >= raindropBudget) wait = Math.max(wait, recent[0] + 60_000 - now);
  return wait;
}

export function noteResponse(limiter: Limiter, headers: Headers, now: number) {
  const remaining = headerNumber(headers, 'X-RateLimit-Remaining', 'RateLimit-Remaining');
  if (remaining !== undefined) limiter.remaining = remaining;
  const reset = resetAt(headers, now);
  if (reset !== undefined) limiter.reset = reset;
}

// MARK: Client

export class RaindropError extends Error {
  readonly status: number;
  constructor(message: string, status = 0) { super(message); this.status = status; }
}

export type Fetcher = (url: string, init: { method: string; headers: Record<string, string>; body?: string }) => Promise<{ status: number; ok: boolean; headers: Headers; json(): Promise<unknown> }>;

export type ClientOptions = { fetch?: Fetcher; sleep?: (ms: number) => Promise<void>; now?: () => number; limiter?: Limiter };

const shared = newLimiter();

export class RaindropClient {
  private readonly token: string;
  private readonly fetcher: Fetcher;
  private readonly sleep: (ms: number) => Promise<void>;
  private readonly now: () => number;
  readonly limiter: Limiter;
  /** Requests sent in this client's life, for tests and status. */
  requests = 0;

  constructor(token: string, options: ClientOptions = {}) {
    this.token = token;
    this.fetcher = options.fetch ?? ((url, init) => globalThis.fetch(url, init));
    this.sleep = options.sleep ?? (ms => new Promise(resolve => setTimeout(resolve, ms)));
    this.now = options.now ?? (() => Date.now());
    this.limiter = options.limiter ?? shared;
  }

  async request(method: 'GET' | 'POST' | 'PUT' | 'DELETE', path: string, body?: unknown): Promise<Record<string, unknown>> {
    for (let attempt = 0; ; attempt++) {
      const wait = limiterWait(this.limiter, this.now());
      if (wait > 0) await this.sleep(wait);
      const now = this.now();
      this.limiter.sent = [...this.limiter.sent.filter(at => now - at < 60_000), now];
      this.requests++;
      const headers: Record<string, string> = { Authorization: `Bearer ${this.token}`, Accept: 'application/json' };
      if (body !== undefined) headers['Content-Type'] = 'application/json';
      let response: Awaited<ReturnType<Fetcher>>;
      try {
        response = await this.fetcher(`${raindropAPI}${path}`, { method, headers, ...(body !== undefined ? { body: JSON.stringify(body) } : {}) });
      } catch {
        throw new RaindropError('Raindrop did not respond.');
      }
      noteResponse(this.limiter, response.headers, this.now());
      const delay = retryDelay(response.status, response.headers, attempt, this.now());
      if (delay !== undefined) {
        if (response.status === 429) this.limiter.remaining = 0;
        await this.sleep(delay);
        continue;
      }
      if (response.status === 401 || response.status === 403) throw new RaindropError('Raindrop rejected the token.', response.status);
      if (response.status === 429) throw new RaindropError('Raindrop is limiting requests. Dear will try again.', 429);
      if (response.status === 404) throw new RaindropError('Raindrop could not find that item.', 404);
      if (!response.ok) throw new RaindropError(`Raindrop returned ${response.status}.`, response.status);
      let parsed: unknown;
      try { parsed = await response.json(); }
      catch { throw new RaindropError('Unexpected reply from Raindrop.', response.status); }
      const row = record(parsed);
      if (!row) throw new RaindropError('Unexpected reply from Raindrop.', response.status);
      if (row.result === false) throw new RaindropError(text(row.errorMessage) || 'Raindrop refused the change.', response.status);
      return row;
    }
  }

  async user(): Promise<string> {
    const user = record((await this.request('GET', '/user')).user);
    const name = text(user?.fullName) || (int(user?._id) !== undefined ? `user ${user?._id}` : '');
    if (!name) throw new RaindropError('Unexpected reply from Raindrop.');
    return name;
  }

  async stats(): Promise<string> {
    return statsSignature(await this.request('GET', '/user/stats'));
  }

  async collections(): Promise<RaindropCollection[]> {
    const roots = await this.request('GET', '/collections');
    const children = await this.request('GET', '/collections/childrens');
    const list = [...(Array.isArray(roots.items) ? roots.items : []), ...(Array.isArray(children.items) ? children.items : [])];
    const seen = new Set<number>();
    return list.flatMap(item => {
      const collection = readCollection(item);
      if (!collection || collection.id <= 0 || seen.has(collection.id)) return [];
      seen.add(collection.id);
      return [collection];
    });
  }

  async page(collection: number, page: number): Promise<Raindrop[]> {
    const reply = await this.request('GET', `/raindrops/${collection}?perpage=${raindropPerPage}&page=${page}&sort=created`);
    return (Array.isArray(reply.items) ? reply.items : []).flatMap(item => { const drop = readRaindrop(item); return drop ? [drop] : []; });
  }

  /** Every page of a collection. `0` is everything except Trash. */
  async all(collection: number, maxPages = 400, stop?: (found: Raindrop[]) => boolean): Promise<Raindrop[]> {
    const found = new Map<number, Raindrop>();
    for (let page = 0; page < maxPages; page++) {
      const items = await this.page(collection, page);
      for (const item of items) found.set(item.id, item);
      if (items.length < raindropPerPage || stop?.([...found.values()])) break;
    }
    return [...found.values()];
  }

  async raindrop(id: number): Promise<Raindrop | undefined> {
    try { return readRaindrop((await this.request('GET', `/raindrop/${id}`)).item); }
    catch (error) {
      if (error instanceof RaindropError && error.status === 404) return;
      throw error;
    }
  }

  static readonly batchLimit = 100;

  async create(fields: RaindropFields, collection: number): Promise<number> {
    const clean = normalizeFields(fields);
    const reply = await this.request('POST', '/raindrop', { link: clean.url, title: clean.title, excerpt: clean.excerpt, note: clean.note, tags: clean.tags, collection: { $id: collection } });
    const id = int(record(reply.item)?._id);
    if (id === undefined) throw new RaindropError('Raindrop did not return a bookmark id.');
    return id;
  }

  /** Batch-creates raindrops (at most 100 per request), throttled through the shared rate limiter. */
  async createBatch(items: { fields: RaindropFields; collection: number }[]): Promise<number[]> {
    if (!items.length) return [];
    const created: number[] = [];
    for (let start = 0; start < items.length; start += RaindropClient.batchLimit) {
      const slice = items.slice(start, start + RaindropClient.batchLimit);
      const payload = slice.map(({ fields, collection }) => {
        const clean = normalizeFields(fields);
        return { link: clean.url, title: clean.title, excerpt: clean.excerpt, note: clean.note, tags: clean.tags, collection: { $id: collection } };
      });
      const reply = await this.request('POST', '/raindrops', { items: payload });
      const rows = Array.isArray(reply.items) ? reply.items : undefined;
      if (!rows || rows.length !== slice.length) throw new RaindropError('Raindrop did not return the created bookmarks.');
      for (const row of rows) {
        const id = int(record(row)?._id);
        if (id === undefined) throw new RaindropError('Raindrop did not return a bookmark id.');
        created.push(id);
      }
    }
    return created;
  }

  async update(id: number, fields: RaindropFields | undefined, collection: number): Promise<void> {
    const clean = fields ? normalizeFields(fields) : undefined;
    await this.request('PUT', `/raindrop/${id}`, clean
      ? { link: clean.url, title: clean.title, excerpt: clean.excerpt, note: clean.note, tags: clean.tags, collection: { $id: collection } }
      : { collection: { $id: collection } });
  }

  /** Moves a raindrop to Raindrop's Trash. One already there is left alone, because deleting it again is permanent. */
  async trash(id: number): Promise<void> {
    const current = await this.raindrop(id);
    if (!current || current.collection === trashCollection) return;
    await this.request('DELETE', `/raindrop/${id}`);
  }

  async createCollection(title: string, parent?: number): Promise<number> {
    const reply = await this.request('POST', '/collection', { title, ...(parent !== undefined ? { parent: { $id: parent } } : {}) });
    const id = int(record(reply.item)?._id);
    if (id === undefined) throw new RaindropError('Raindrop did not return a collection id.');
    return id;
  }

  async updateCollection(id: number, title: string, parent?: number): Promise<void> {
    await this.request('PUT', `/collection/${id}`, { title, ...(parent !== undefined ? { parent: { $id: parent } } : {}) });
  }

  /** Removes a collection. Its raindrops go to Raindrop's Trash. */
  async removeCollection(id: number): Promise<void> {
    if (id <= 0) return;
    await this.request('DELETE', `/collection/${id}`);
  }

  async existing(url: string): Promise<number[]> {
    const reply = await this.request('POST', '/import/url/exists', { urls: [url] });
    return Array.isArray(reply.ids) ? reply.ids.filter((id): id is number => typeof id === 'number' && Number.isInteger(id)) : [];
  }
}
