// Readwise highlights as notes: one note per book, article, or podcast in a Readwise folder.
// The Mac and iPhone build the same markdown; `shared/readwise-fixtures.json` pins it.
// The browser calls readwise.io directly: its API answers CORS for my.dearnotes.app.

import { namedNoteID } from './kanban/model.ts';

export type ReadwiseTag = { name?: unknown };
export type ReadwiseHighlight = {
  id: number;
  text?: string | null;
  note?: string | null;
  location?: number | null;
  tags?: ReadwiseTag[] | null;
  is_deleted?: boolean;
  is_discard?: boolean;
};
export type ReadwiseBook = {
  user_book_id: number;
  is_deleted?: boolean;
  title?: string | null;
  readable_title?: string | null;
  author?: string | null;
  category?: string | null;
  source_url?: string | null;
  unique_url?: string | null;
  readwise_url?: string | null;
  book_tags?: ReadwiseTag[] | null;
  highlights?: ReadwiseHighlight[] | null;
};

export const readwiseFolder = 'Readwise';
export const readwiseIcon = 'fa-quote-right';
export const readwiseMarker = '<!-- dear-readwise ';
export const myNotesHeading = '## My notes';
export const readwiseSyncEvery = 15 * 60_000;
export const readwiseTokenURL = 'https://readwise.io/access_token';
const readwiseAPI = 'https://readwise.io/api/v2';
const readwiseRoot = /^Readwise(?: \d+)?$/;

export const isReadwiseRoot = (folder: string) => readwiseRoot.test(folder);

/** Top-level Readwise folders, including "Readwise 2", whether or not appearance has listed them yet. */
export function readwiseRoots(folders: readonly string[]): string[] {
  return [...new Set(folders.map(folder => folder.split('/')[0]).filter(isReadwiseRoot))].sort();
}

export function isReadwiseFolder(folder: string | undefined, integrationFolders: readonly string[]): boolean {
  const top = folder?.split('/')[0] ?? '';
  return !!top && isReadwiseRoot(top) && integrationFolders.includes(top);
}

/** The same record name on every client, so two devices syncing at once write one note. */
export function readwiseNoteID(userBookId: number): Promise<string> {
  return namedNoteID('readwise', String(userBookId));
}

export function readwiseID(body: string): number | undefined {
  const match = /<!-- dear-readwise (\d+) -->/.exec(body);
  return match ? Number(match[1]) : undefined;
}

const oneLine = (value: unknown) => typeof value === 'string' ? value.replace(/\s+/g, ' ').trim() : '';
const splitLines = (value: string) => value.replace(/\r\n/g, '\n').split('\n');
const webURL = (value: unknown) => {
  const url = oneLine(value);
  return /^https?:\/\/\S+$/i.test(url) ? url : '';
};
const tagNames = (tags: unknown) => Array.isArray(tags) ? tags.map(tag => oneLine((tag as ReadwiseTag | null)?.name)).filter(Boolean) : [];
const categories = new Map([['books', 'Book'], ['articles', 'Article'], ['tweets', 'Tweet'], ['podcasts', 'Podcast'], ['supplementals', 'Supplemental']]);

function categoryLabel(value: unknown): string {
  const raw = oneLine(value);
  if (!raw) return '';
  return categories.get(raw.toLowerCase()) ?? raw[0].toUpperCase() + raw.slice(1);
}

export function readwiseTitle(book: ReadwiseBook): string {
  return oneLine(book.readable_title) || oneLine(book.title) || 'Untitled';
}

/** Highlights still in Readwise, in reading order. Deleted and discarded ones leave. */
export function readwiseHighlights(book: ReadwiseBook): ReadwiseHighlight[] {
  const at = (row: ReadwiseHighlight) => typeof row.location === 'number' && Number.isFinite(row.location) ? row.location : Infinity;
  return (Array.isArray(book.highlights) ? book.highlights : [])
    .filter(row => row && !row.is_deleted && !row.is_discard && typeof row.text === 'string' && row.text.trim())
    .sort((a, b) => (at(a) === at(b) ? 0 : at(a) < at(b) ? -1 : 1) || a.id - b.id);
}

/** Everything after the first `## My notes` line, exactly as written. */
export function keptNotes(body: string): string {
  const lines = splitLines(body);
  const index = lines.findIndex(line => line.trimEnd() === myNotesHeading);
  return index < 0 ? '' : lines.slice(index + 1).join('\n');
}

export function readwiseBody(book: ReadwiseBook, kept = ''): string {
  const out = [`# ${readwiseTitle(book)}`, `${readwiseMarker}${book.user_book_id} -->`, ''];
  const meta: string[] = [];
  const author = oneLine(book.author);
  const category = categoryLabel(book.category);
  const source = webURL(book.source_url) || webURL(book.unique_url) || webURL(book.readwise_url);
  const tags = tagNames(book.book_tags);
  if (author) meta.push(`- Author: ${author}`);
  if (category) meta.push(`- Category: ${category}`);
  if (source) meta.push(`- Source: ${source}`);
  if (tags.length) meta.push(`- Tags: ${tags.join(', ')}`);
  if (meta.length) out.push(...meta, '');
  out.push('## Highlights', '');
  const shown = readwiseHighlights(book);
  if (!shown.length) out.push('_No highlights._', '');
  for (const row of shown) {
    for (const line of splitLines((row.text ?? '').trim()).map(line => line.trimEnd())) out.push(line ? `> ${line}` : '>');
    const note = splitLines(typeof row.note === 'string' ? row.note.trim() : '').map(line => line.trimEnd()).filter(Boolean);
    const labels = tagNames(row.tags);
    if (note.length || labels.length) {
      out.push('');
      if (note.length) out.push(`- Note: ${note[0]}`, ...note.slice(1).map(line => `  ${line}`));
      if (labels.length) out.push(`- Tags: ${labels.join(', ')}`);
    }
    out.push('');
  }
  return `${out.join('\n')}\n${myNotesHeading}\n${kept}`;
}

/** Dear owns everything above `## My notes` and rewrites it; the person's text below it stays. */
export function mergeReadwiseBody(existing: string, book: ReadwiseBook): string {
  return readwiseBody(book, keptNotes(existing));
}

export function readwiseFileBase(title: string): string {
  const cleaned = title.replace(/[/\\:*?"<>|]/g, '-').replace(/^[. ]+|[. ]+$/g, '').slice(0, 60).trim();
  return cleaned || 'Untitled';
}

// MARK: API

export class ReadwiseAuthError extends Error {}

type Fetcher = (url: string, init: RequestInit) => Promise<Response>;
export type ReadwiseDeps = { fetcher: Fetcher; sleep: (ms: number) => Promise<void>; now: () => Date };

export const browserDeps = (): ReadwiseDeps => ({
  fetcher: (url, init) => fetch(url, init),
  sleep: ms => new Promise(resolve => setTimeout(resolve, ms)),
  now: () => new Date(),
});

const headers = (token: string) => ({ Authorization: `Token ${token.trim()}` });

/** `GET /auth/` answers 204 for a valid token. */
export async function checkReadwiseToken(token: string, fetcher: Fetcher = browserDeps().fetcher): Promise<void> {
  if (!token.trim()) throw new Error('Paste a token first.');
  let response: Response;
  try { response = await fetcher(`${readwiseAPI}/auth/`, { headers: headers(token), credentials: 'omit' }); }
  catch { throw new Error('Readwise did not respond.'); }
  if (response.status === 204) return;
  if (response.status === 401 || response.status === 403) throw new ReadwiseAuthError('Readwise rejected the token.');
  throw new Error(`Readwise answered ${response.status}.`);
}

export type ExportPage = { results: ReadwiseBook[]; nextPageCursor: string };
export type ExportQuery = { pageCursor?: string; updatedAfter?: string; ids?: number[]; includeDeleted?: boolean };

export function parseExportPage(value: unknown): ExportPage {
  if (!value || typeof value !== 'object') throw new Error('Unexpected reply from Readwise.');
  const raw = value as { results?: unknown; nextPageCursor?: unknown };
  if (!Array.isArray(raw.results)) throw new Error('Unexpected reply from Readwise.');
  const results = raw.results.filter((row): row is ReadwiseBook => !!row && typeof row === 'object' && Number.isSafeInteger((row as ReadwiseBook).user_book_id));
  const cursor = raw.nextPageCursor;
  return { results, nextPageCursor: typeof cursor === 'string' || typeof cursor === 'number' ? String(cursor) : '' };
}

export function exportURL(query: ExportQuery): string {
  const params = new URLSearchParams();
  if (query.updatedAfter) params.set('updatedAfter', query.updatedAfter);
  if (query.ids?.length) params.set('ids', query.ids.join(','));
  if (query.includeDeleted) params.set('includeDeleted', 'true');
  if (query.pageCursor) params.set('pageCursor', query.pageCursor);
  const search = params.toString();
  return `${readwiseAPI}/export/${search ? `?${search}` : ''}`;
}

/** Waits out a 429 for the seconds in `Retry-After` (60 when the browser cannot read the header). */
export async function fetchExportPage(token: string, query: ExportQuery, deps: ReadwiseDeps): Promise<ExportPage> {
  for (let attempt = 1; ; attempt++) {
    let response: Response;
    try { response = await deps.fetcher(exportURL(query), { headers: headers(token), credentials: 'omit' }); }
    catch { throw new Error('Readwise did not respond.'); }
    if (response.status === 429 && attempt < 6) {
      const seconds = Number(response.headers.get('Retry-After'));
      await deps.sleep((Number.isFinite(seconds) && seconds > 0 ? Math.min(seconds, 600) : 60) * 1000);
      continue;
    }
    if (response.status === 401 || response.status === 403) throw new ReadwiseAuthError('Readwise rejected the token. Save a new one.');
    if (!response.ok) throw new Error(`Readwise answered ${response.status}.`);
    return parseExportPage(await response.json());
  }
}

// MARK: Sync

/** Per device. `cursor` is where an interrupted first sync picks up; `lastSync` starts the next `updatedAfter`. */
export type ReadwiseState = { key?: string; lastSync?: string; started?: string; cursor?: string; lastRun?: number };
export type ReadwiseSink = {
  upsert(book: ReadwiseBook): Promise<void>;
  trash(userBookId: number): Promise<void>;
  save(state: ReadwiseState): void;
  stopped?(): boolean;
};
export type ReadwiseResult = { upserted: number; trashed: number; finished: boolean };

const idBatch = 50;

function joinBooks(prior: ReadwiseBook, next: ReadwiseBook): ReadwiseBook {
  const rows = new Map<number, ReadwiseHighlight>();
  for (const row of [...(prior.highlights ?? []), ...(next.highlights ?? [])]) if (row) rows.set(row.id, row);
  return { ...prior, ...next, highlights: [...rows.values()] };
}

/**
 * The first run pages through the whole export and saves the cursor after each page, so an interrupted run resumes.
 * Later runs ask for items changed since the last run, including deleted ones, then read each changed item in full
 * so its note lists every highlight it still has.
 */
export async function runReadwiseSync(token: string, state: ReadwiseState, sink: ReadwiseSink, deps: ReadwiseDeps): Promise<ReadwiseResult> {
  const started = state.started ?? deps.now().toISOString();
  const base = { key: state.key, lastRun: state.lastRun };
  const result: ReadwiseResult = { upserted: 0, trashed: 0, finished: false };
  const seen = new Map<number, ReadwiseBook>();
  const stopped = () => sink.stopped?.() ?? false;
  const put = async (book: ReadwiseBook) => {
    const prior = seen.get(book.user_book_id);
    const joined = prior ? joinBooks(prior, book) : book;
    seen.set(book.user_book_id, joined);
    await sink.upsert(joined);
    result.upserted++;
  };
  const drop = async (book: ReadwiseBook) => {
    await sink.trash(book.user_book_id);
    result.trashed++;
  };
  if (!state.lastSync) {
    let cursor = state.cursor;
    do {
      const page = await fetchExportPage(token, { pageCursor: cursor }, deps);
      for (const book of page.results) {
        if (stopped()) return result;
        await (book.is_deleted ? drop(book) : put(book));
      }
      cursor = page.nextPageCursor || undefined;
      if (cursor) sink.save({ ...base, started, cursor });
    } while (cursor);
  } else {
    const changed = new Set<number>();
    let cursor: string | undefined;
    do {
      const page = await fetchExportPage(token, { updatedAfter: state.lastSync, includeDeleted: true, pageCursor: cursor }, deps);
      for (const book of page.results) {
        if (stopped()) return result;
        if (book.is_deleted) await drop(book);
        else changed.add(book.user_book_id);
      }
      cursor = page.nextPageCursor || undefined;
    } while (cursor);
    const ids = [...changed];
    for (let index = 0; index < ids.length; index += idBatch) {
      let page: string | undefined;
      do {
        const reply = await fetchExportPage(token, { ids: ids.slice(index, index + idBatch), pageCursor: page }, deps);
        for (const book of reply.results) {
          if (stopped()) return result;
          if (!book.is_deleted) await put(book);
        }
        page = reply.nextPageCursor || undefined;
      } while (page);
    }
  }
  sink.save({ ...base, lastSync: started });
  result.finished = true;
  return result;
}

/** A short fingerprint of the token, so a token for another Readwise account starts a fresh first sync. */
export async function tokenKey(token: string): Promise<string> {
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(token.trim())));
  return [...digest.slice(0, 6)].map(byte => byte.toString(16).padStart(2, '0')).join('');
}

const stateKey = 'dear.readwise.state';
type Jar = Pick<Storage, 'getItem' | 'setItem'>;

function browserJar(): Jar | null {
  try { return globalThis.localStorage ?? null; }
  catch { return null; }
}

export function readReadwiseState(jar: Jar | null = browserJar()): ReadwiseState {
  try {
    const raw = JSON.parse(jar?.getItem(stateKey) ?? '') as Record<string, unknown>;
    const text = (value: unknown) => typeof value === 'string' && value ? value : undefined;
    const state: ReadwiseState = {};
    if (text(raw.key)) state.key = text(raw.key);
    if (text(raw.lastSync)) state.lastSync = text(raw.lastSync);
    if (text(raw.started)) state.started = text(raw.started);
    if (text(raw.cursor)) state.cursor = text(raw.cursor);
    if (typeof raw.lastRun === 'number' && Number.isFinite(raw.lastRun)) state.lastRun = raw.lastRun;
    return state;
  } catch {
    return {};
  }
}

export function writeReadwiseState(state: ReadwiseState, jar: Jar | null = browserJar()) {
  try { jar?.setItem(stateKey, JSON.stringify(state)); } catch { /* private mode syncs from the start next time */ }
}

/** State for this token: a different account starts over. */
export function stateForKey(state: ReadwiseState, key: string): ReadwiseState {
  return state.key === key ? state : { key };
}

export function readwiseDue(state: ReadwiseState, now: number): boolean {
  return !state.lastRun || now - state.lastRun >= readwiseSyncEvery;
}
