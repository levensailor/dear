// The bill service address and read token. A copy saved on any Dear app works on the others.
// The Gmail refresh token stays on the service and is never written here.

import { billRecord } from './cloudSchema.ts';
import { errorCode, type PrivateDatabase } from './cloud.ts';
import { accountLast4, applyBillHistory, type BillPoint, type Note } from './library.ts';

export type BridgeSlot = { value: string; modified: number };
export type BridgeBook = { url?: BridgeSlot; token?: BridgeSlot; enabled?: BridgeSlot };
export type BridgeSettings = { url: string; token: string; enabled: boolean };

const storageKey = 'dear.bill-bridge';
const recordName = 'Dear-Bill-Bridge-v1';
const recordType = 'DearAppearance';
const listeners = new Set<() => void>();
type Jar = Pick<Storage, 'getItem' | 'setItem'>;

function browserJar(): Jar | null {
  try { return globalThis.localStorage ?? null; }
  catch { return null; }
}

function slot(value: unknown, modified: unknown): BridgeSlot | undefined {
  const text = typeof value === 'string' ? value : '';
  const when = typeof modified === 'number' && Number.isFinite(modified) && modified >= 0 ? Math.round(modified) : 0;
  if (!text && when <= 0) return;
  return { value: text, modified: when };
}

export function bridgeBook(jar: Jar | null = browserJar()): BridgeBook {
  if (!jar) return {};
  try {
    const parsed = JSON.parse(jar.getItem(storageKey) ?? '') as { url?: unknown; token?: unknown; enabled?: unknown };
    const book: BridgeBook = {};
    const url = readSlot(parsed.url);
    const token = readSlot(parsed.token);
    const enabled = readSlot(parsed.enabled);
    if (url) book.url = url;
    if (token) book.token = token;
    if (enabled) book.enabled = enabled;
    return book;
  } catch {
    return {};
  }
}

function readSlot(value: unknown): BridgeSlot | undefined {
  if (!value || typeof value !== 'object') return;
  const row = value as { value?: unknown; modified?: unknown };
  return slot(row.value, row.modified);
}

export function bridgeSettings(jar: Jar | null = browserJar()): BridgeSettings {
  const book = bridgeBook(jar);
  return {
    url: book.url?.value ?? '',
    token: book.token?.value ?? '',
    enabled: book.enabled?.value === 'yes',
  };
}

export function subscribeBridge(listener: () => void): () => void {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}

export function saveBridge(next: BridgeSettings, jar: Jar | null = browserJar(), now = Date.now()) {
  const url = normalizeBridge(next.url);
  const book: BridgeBook = {};
  if (url || next.url.trim()) book.url = { value: url, modified: now };
  else book.url = { value: '', modified: now };
  book.token = { value: next.token.trim(), modified: now };
  book.enabled = { value: next.enabled ? 'yes' : 'no', modified: now };
  const encoded = JSON.stringify(book);
  if (jar?.getItem(storageKey) === encoded) return;
  jar?.setItem(storageKey, encoded);
  listeners.forEach(listener => listener());
}

export function normalizeBridge(value: string): string {
  const trimmed = value.trim();
  if (!trimmed) return '';
  try {
    const url = new URL(trimmed);
    if (url.protocol !== 'https:' || !url.hostname || url.username || url.password) return '';
    return url.origin + (url.pathname === '/' ? '' : url.pathname.replace(/\/$/, ''));
  } catch {
    return '';
  }
}

function mergeSlot(local: BridgeSlot | undefined, remote: BridgeSlot | undefined, now: number): { slot?: BridgeSlot; writeLocal: boolean; writeRemote: boolean } {
  const localSet = !!local && (local.value !== '' || local.modified > 0);
  const remoteSet = !!remote && (remote.value !== '' || remote.modified > 0);
  if (!localSet && !remoteSet) return { writeLocal: false, writeRemote: false };
  if (!localSet && remote) return { slot: remote, writeLocal: true, writeRemote: false };
  if (local && !remoteSet) {
    const slot = local.modified > 0 ? local : { value: local.value, modified: now };
    return { slot, writeLocal: slot.modified !== local.modified, writeRemote: true };
  }
  if (!local || !remote) return { writeLocal: false, writeRemote: false };
  if (local.value === remote.value) {
    const modified = Math.max(local.modified, remote.modified);
    return { slot: { value: local.value, modified }, writeLocal: local.modified !== modified, writeRemote: remote.modified !== modified };
  }
  if (local.modified === 0) return { slot: remote, writeLocal: true, writeRemote: false };
  if (remote.modified > local.modified) return { slot: remote, writeLocal: true, writeRemote: false };
  if (local.modified > remote.modified) return { slot: local, writeLocal: false, writeRemote: true };
  return { slot: remote, writeLocal: true, writeRemote: false };
}

export function mergeBridge(local: BridgeBook, remote: BridgeBook | undefined, now: number): { book: BridgeBook; writeLocal: boolean; writeRemote: boolean } {
  const book: BridgeBook = {};
  let writeLocal = false;
  let writeRemote = false;
  for (const key of ['url', 'token', 'enabled'] as const) {
    const merged = mergeSlot(local[key], remote?.[key], now);
    if (merged.slot) book[key] = merged.slot;
    writeLocal = writeLocal || merged.writeLocal;
    writeRemote = writeRemote || merged.writeRemote;
  }
  return { book, writeLocal, writeRemote };
}

function cloudSlot(value: unknown, kind: 'url' | 'token' | 'enabled'): BridgeSlot | undefined {
  const parsed = readSlot(value);
  if (!parsed) return;
  if (kind === 'url' && parsed.value && !normalizeBridge(parsed.value)) throw new Error('Invalid bill bridge');
  if (kind === 'token' && parsed.value && !/^[\x21-\x7E]{32,512}$/.test(parsed.value)) throw new Error('Invalid bill bridge');
  if (kind === 'enabled' && parsed.value !== 'yes' && parsed.value !== 'no') throw new Error('Invalid bill bridge');
  return parsed;
}

export function parseBridgeBook(payload: string): BridgeBook {
  if (payload.length > 16_000) throw new Error('Oversized bill bridge');
  const value = JSON.parse(payload) as { url?: unknown; token?: unknown; enabled?: unknown };
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('Invalid bill bridge');
  const book: BridgeBook = {};
  if (value.url !== undefined) {
    const url = cloudSlot(value.url, 'url');
    if (url) book.url = url;
  }
  if (value.token !== undefined) {
    const token = cloudSlot(value.token, 'token');
    if (token) book.token = token;
  }
  if (value.enabled !== undefined) {
    const enabled = cloudSlot(value.enabled, 'enabled');
    if (enabled) book.enabled = enabled;
  }
  return book;
}

export function encodeBridgeBook(book: BridgeBook): string {
  const payload: Record<string, BridgeSlot> = {};
  if (book.url) payload.url = book.url;
  if (book.token) payload.token = book.token;
  if (book.enabled) payload.enabled = book.enabled;
  return JSON.stringify(payload);
}

function replaceBook(book: BridgeBook, jar: Jar | null = browserJar()) {
  const encoded = JSON.stringify(book);
  if (jar?.getItem(storageKey) === encoded) return;
  jar?.setItem(storageKey, encoded);
  listeners.forEach(listener => listener());
}

async function fetchBook(database: PrivateDatabase): Promise<{ book: BridgeBook; tag?: string } | undefined> {
  const result = await database.fetchRecords(recordName);
  const record = result.records?.[0];
  const failure = result.errors?.[0];
  if (record?.serverErrorCode === 'NOT_FOUND' || record?.serverErrorCode === 'UNKNOWN_ITEM') return;
  if (failure) throw failure;
  if (record?.serverErrorCode) throw record;
  if (!record) return;
  const payload = record.fields?.payload?.value;
  if (typeof payload !== 'string') throw new Error('Invalid bill bridge');
  return { book: parseBridgeBook(payload), tag: record.recordChangeTag };
}

let tail: Promise<void> = Promise.resolve();

export function syncBridge(database: PrivateDatabase, now = Date.now()): Promise<void> {
  const run = tail.then(() => syncOnce(database, now));
  tail = run.then(() => undefined, () => undefined);
  return run;
}

async function syncOnce(database: PrivateDatabase, now: number) {
  let remote: { book: BridgeBook; tag?: string } | undefined;
  try { remote = await fetchBook(database); }
  catch (error) {
    if (errorCode(error) === 'NOT_FOUND' || errorCode(error) === 'UNKNOWN_ITEM') remote = undefined;
    else throw error;
  }
  const merged = mergeBridge(bridgeBook(), remote?.book, now);
  if (merged.writeLocal) replaceBook(merged.book);
  if (!merged.writeRemote) return;
  const payload = encodeBridgeBook(merged.book);
  parseBridgeBook(payload);
  await database.saveRecords({
    recordName,
    recordType,
    ...(remote?.tag ? { recordChangeTag: remote.tag } : {}),
    fields: { payload: { value: payload } },
  });
  try { await database.saveRecords(billRecord(merged.book)); } catch { /* the payload record remains */ }
}

export async function connectGmail(settings: BridgeSettings = bridgeSettings()): Promise<string | undefined> {
  const base = normalizeBridge(settings.url);
  if (!base || !/^[\x21-\x7E]{32,512}$/.test(settings.token)) return;
  const exp = String(Math.floor(Date.now() / 1000) + 600);
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(settings.token), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const mac = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(exp));
  const sig = [...new Uint8Array(mac)].map(byte => byte.toString(16).padStart(2, '0')).join('');
  return `${base}/gmail/start?exp=${exp}&sig=${sig}`;
}

async function authed(base: string, token: string, path: string, init: RequestInit = {}): Promise<Response> {
  return fetch(new URL(path, base.endsWith('/') ? base : `${base}/`), {
    ...init,
    headers: { Authorization: `Bearer ${token}`, Accept: 'application/json', ...(init.body ? { 'Content-Type': 'application/json' } : {}), ...init.headers },
  });
}

export type MailSearch = { searched: boolean; matched: number; skipped: number };

export function syncLabel(result: MailSearch | undefined): string {
  if (!result) return 'Add the bridge address and read token first.';
  if (!result.searched) return 'Connect Gmail in Settings.';
  if (!result.matched) return 'No new statement.';
  return result.matched === 1 ? 'Saved 1 statement.' : `Saved ${result.matched} statements.`;
}

/** Registers the open tiles and runs a Gmail search now, even when the daily switch is off. */
export async function searchGmail(notes: Note[], settings: BridgeSettings = bridgeSettings()): Promise<MailSearch | undefined> {
  const base = normalizeBridge(settings.url);
  if (!base || settings.token.length < 32 || !notes.length) return;
  const accounts = notes.filter(note => !note.partial).map(note => ({
    id: note.id.toUpperCase(),
    title: note.title,
    provider: providerOf(note.body),
    account_last4: accountLast4(accountOf(note.body)),
  }));
  const registered = await authed(base, settings.token, '/v1/accounts', { method: 'POST', body: JSON.stringify({ accounts }) });
  if (!registered.ok) return;
  const scan = await authed(base, settings.token, '/v1/gmail/scan?now=1');
  if (!scan.ok) return;
  const payload = await scan.json() as Partial<MailSearch>;
  return { searched: Boolean(payload.searched), matched: Number(payload.matched) || 0, skipped: Number(payload.skipped) || 0 };
}

export async function pushScan(settings: BridgeSettings = bridgeSettings()): Promise<void> {
  const base = normalizeBridge(settings.url);
  if (!base || settings.token.length < 32) return;
  await authed(base, settings.token, '/v1/scan', { method: 'POST', body: JSON.stringify({ enabled: settings.enabled }) });
}

type History = { accounts?: { note_id?: string; months?: BillPoint[] }[] };

/** Registers the open tiles and returns a new note body when the service has months to add. */
export async function pullBillHistory(notes: Note[], settings: BridgeSettings = bridgeSettings()): Promise<{ id: string; body: string }[]> {
  const base = normalizeBridge(settings.url);
  if (!base || settings.token.length < 32) return [];
  const accounts = notes.filter(note => !note.partial).map(note => ({
    id: note.id.toUpperCase(),
    title: note.title,
    provider: providerOf(note.body),
    account_last4: accountLast4(accountOf(note.body)),
  }));
  const registered = await authed(base, settings.token, '/v1/accounts', { method: 'POST', body: JSON.stringify({ accounts }) });
  if (!registered.ok) return [];
  const history = await authed(base, settings.token, '/v1/bills/history');
  if (!history.ok) return [];
  const payload = await history.json() as History;
  const updates: { id: string; body: string }[] = [];
  for (const row of payload.accounts ?? []) {
    if (!row.note_id || !row.months) continue;
    const note = notes.find(item => item.id.toUpperCase() === row.note_id!.toUpperCase());
    if (!note) continue;
    const body = applyBillHistory(note.body, row.months);
    if (body) updates.push({ id: note.id, body });
  }
  return updates;
}

function frontValue(body: string, key: string): string {
  const block = body.match(/^---\r?\n([\s\S]*?)\r?\n---/);
  const line = block?.[1].match(new RegExp(`^${key}:[ \\t]*(.*)$`, 'm'));
  return line?.[1].trim().replace(/^['"]|['"]$/g, '') ?? '';
}

function providerOf(body: string): string { return frontValue(body, 'provider'); }
function accountOf(body: string): string { return frontValue(body, 'account'); }
