// The Raindrop Test token. This browser keeps a copy, and a private iCloud record of its own carries it
// to the Mac and iPhone. It is separate from Dear-Host-Tokens-v1, so an older app that rewrites that record
// cannot drop it. The token is never written into a note or a log.

import { errorCode, type PrivateDatabase } from './cloud.ts';
import { mergeSlot } from './hostTokenSync.ts';
import type { TokenSlot } from './hostTokens.ts';

export const raindropTokenID = 'Dear-Raindrop-Token-v1';
const recordType = 'DearAppearance';
const storageKey = 'dear.raindrop-token';
const tokenPattern = /^[\x21-\x7E]{1,512}$/;
type Jar = Pick<Storage, 'getItem' | 'setItem'>;
const listeners = new Set<() => void>();

function browserJar(): Jar | null {
  try { return globalThis.localStorage ?? null; }
  catch { return null; }
}

export function raindropSlot(jar: Jar | null = browserJar()): TokenSlot | undefined {
  if (!jar) return;
  try {
    const row = JSON.parse(jar.getItem(storageKey) ?? '') as { token?: unknown; modified?: unknown };
    const token = typeof row.token === 'string' ? row.token.trim() : '';
    const modified = typeof row.modified === 'number' && Number.isFinite(row.modified) && row.modified >= 0 ? row.modified : 0;
    if (!token && modified <= 0) return;
    return { token, modified };
  } catch {
    return;
  }
}

export const raindropToken = (jar: Jar | null = browserJar()) => raindropSlot(jar)?.token ?? '';

function write(slot: TokenSlot | undefined, jar: Jar | null = browserJar()) {
  const next = JSON.stringify(slot ?? { token: '', modified: 0 });
  if (jar?.getItem(storageKey) === next) return;
  jar?.setItem(storageKey, next);
  listeners.forEach(listener => listener());
}

/** An empty token with a time is a revoke, so the other devices drop theirs too. */
export function saveRaindropToken(token: string, modified = Date.now(), jar: Jar | null = browserJar()) {
  const value = token.trim();
  if (value && !tokenPattern.test(value)) throw new Error('That does not look like a Raindrop token.');
  write({ token: value, modified }, jar);
}

export function subscribeRaindropToken(listener: () => void): () => void {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}

export function parseRaindropTokenPayload(payload: string): TokenSlot | undefined {
  if (payload.length > 4_000) throw new Error('Invalid Raindrop token');
  const row = JSON.parse(payload) as { token?: unknown; modified?: unknown };
  if (!row || typeof row !== 'object' || typeof row.token !== 'string' || typeof row.modified !== 'number' || !Number.isFinite(row.modified)) throw new Error('Invalid Raindrop token');
  const modified = Math.round(row.modified);
  if (modified < 0 || modified > 1e15) throw new Error('Invalid Raindrop token');
  if (row.token !== '' && !tokenPattern.test(row.token)) throw new Error('Invalid Raindrop token');
  if (!row.token && modified <= 0) return;
  return { token: row.token, modified };
}

export function encodeRaindropTokenPayload(slot: TokenSlot): string {
  return JSON.stringify({ token: slot.token, modified: slot.modified });
}

async function fetchSlot(database: PrivateDatabase): Promise<{ slot?: TokenSlot; tag?: string } | undefined> {
  const result = await database.fetchRecords(raindropTokenID);
  const record = result.records?.[0];
  const failure = result.errors?.[0];
  if (record?.serverErrorCode === 'NOT_FOUND' || record?.serverErrorCode === 'UNKNOWN_ITEM') return;
  if (failure) throw failure;
  if (record?.serverErrorCode) throw record;
  if (!record) return;
  const payload = record.fields?.payload?.value;
  if (typeof payload !== 'string') throw new Error('Invalid Raindrop token');
  return { slot: parseRaindropTokenPayload(payload), tag: record.recordChangeTag };
}

let tail: Promise<void> = Promise.resolve();

export function syncRaindropToken(database: PrivateDatabase, now = Date.now(), jar: Jar | null = browserJar()): Promise<void> {
  const run = tail.then(() => syncOnce(database, now, jar));
  tail = run.then(() => undefined, () => undefined);
  return run;
}

async function syncOnce(database: PrivateDatabase, now: number, jar: Jar | null) {
  let remote: { slot?: TokenSlot; tag?: string } | undefined;
  try { remote = await fetchSlot(database); }
  catch (error) {
    if (errorCode(error) === 'NOT_FOUND' || errorCode(error) === 'UNKNOWN_ITEM') remote = undefined;
    else throw error;
  }
  const merged = mergeSlot(raindropSlot(jar), remote?.slot, now, false);
  if (merged.writeLocal) write(merged.slot, jar);
  if (!merged.writeRemote || !merged.slot) return;
  await database.saveRecords({
    recordName: raindropTokenID,
    recordType,
    ...(remote?.tag ? { recordChangeTag: remote.tag } : {}),
    fields: { payload: { value: encodeRaindropTokenPayload(merged.slot) } },
  });
}
