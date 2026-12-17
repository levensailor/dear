// GitHub and GitLab tokens entered on any Dear app. The record is the private DearAppearance type
// so it uses the payload field that already exists. The token is not a note.

import { errorCode, type PrivateDatabase } from './cloud.ts';
import { hostTokenRecord } from './cloudSchema.ts';
import { hostTokenBook, normalizeOrigin, replaceHostTokenBook, type HostTokenBook, type TokenSlot } from './hostTokens.ts';

export const hostTokensID = 'Dear-Host-Tokens-v1';
const recordType = 'DearAppearance';
const tokenPattern = /^[\x21-\x7E]{1,512}$/;

export function mergeSlot(local: TokenSlot | undefined, remote: TokenSlot | undefined, now: number, localIsSource: boolean): { slot?: TokenSlot; writeLocal: boolean; writeRemote: boolean } {
  const localSet = !!local && (local.token !== '' || local.modified > 0);
  const remoteSet = !!remote && (remote.token !== '' || remote.modified > 0);
  if (!localSet && !remoteSet) return { writeLocal: false, writeRemote: false };
  if (!localSet && remote) return { slot: remote, writeLocal: true, writeRemote: false };
  if (local && !remoteSet) {
    const slot = local.modified > 0 ? local : { token: local.token, modified: now };
    return { slot, writeLocal: slot.modified !== local.modified, writeRemote: true };
  }
  if (!local || !remote) return { writeLocal: false, writeRemote: false };
  if (local.token === remote.token) {
    const modified = Math.max(local.modified, remote.modified);
    const slot = { token: local.token, modified };
    return { slot, writeLocal: local.modified !== modified, writeRemote: remote.modified !== modified };
  }
  // A token saved in this browser before syncing yields to the copy already in iCloud.
  if (!localIsSource && local.modified === 0) return { slot: remote, writeLocal: true, writeRemote: false };
  // A token already in the Keychain is the one the native app is using. Publish it once.
  if (localIsSource && local.modified === 0) {
    const slot = { token: local.token, modified: now };
    return { slot, writeLocal: true, writeRemote: true };
  }
  if (remote.modified > local.modified) return { slot: remote, writeLocal: true, writeRemote: false };
  if (local.modified > remote.modified) return { slot: local, writeLocal: false, writeRemote: true };
  return { slot: remote, writeLocal: true, writeRemote: false };
}

export function mergeBooks(local: HostTokenBook, remote: HostTokenBook | undefined, now: number, localIsSource: boolean): { book: HostTokenBook; writeLocal: boolean; writeRemote: boolean } {
  const book: HostTokenBook = { gitlab: {} };
  let writeLocal = false;
  let writeRemote = false;
  const github = mergeSlot(local.github, remote?.github, now, localIsSource);
  if (github.slot) book.github = github.slot;
  writeLocal = writeLocal || github.writeLocal;
  writeRemote = writeRemote || github.writeRemote;
  const origins = new Set([...Object.keys(local.gitlab), ...Object.keys(remote?.gitlab ?? {})]);
  for (const origin of origins) {
    const merged = mergeSlot(local.gitlab[origin], remote?.gitlab[origin], now, localIsSource);
    if (merged.slot) book.gitlab[origin] = merged.slot;
    writeLocal = writeLocal || merged.writeLocal;
    writeRemote = writeRemote || merged.writeRemote;
  }
  return { book, writeLocal, writeRemote };
}

function cloudSlot(value: unknown): TokenSlot | undefined {
  if (!value || typeof value !== 'object') throw new Error('Invalid host token');
  const row = value as { token?: unknown; modified?: unknown };
  if (typeof row.token !== 'string' || typeof row.modified !== 'number' || !Number.isFinite(row.modified)) throw new Error('Invalid host token');
  const modified = Math.round(row.modified);
  if (modified < 0 || modified > 1e15) throw new Error('Invalid host token');
  if (row.token !== '' && !tokenPattern.test(row.token)) throw new Error('Invalid host token');
  if (!row.token && modified <= 0) return;
  return { token: row.token, modified };
}

export function parseHostTokenBook(payload: string): HostTokenBook {
  if (payload.length > 16_000) throw new Error('Oversized host tokens');
  const value = JSON.parse(payload) as { github?: unknown; gitlab?: unknown };
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('Invalid host token');
  const book: HostTokenBook = { gitlab: {} };
  if (value.github !== undefined) {
    const github = cloudSlot(value.github);
    if (github) book.github = github;
  }
  if (value.gitlab !== undefined) {
    if (!value.gitlab || typeof value.gitlab !== 'object' || Array.isArray(value.gitlab)) throw new Error('Invalid host token');
    const entries = Object.entries(value.gitlab);
    if (entries.length > 30) throw new Error('Invalid host token');
    for (const [origin, entry] of entries) {
      const host = normalizeOrigin(origin);
      if (host !== origin || !origin.startsWith('https://')) throw new Error('Invalid host token');
      const slot = cloudSlot(entry);
      if (slot) book.gitlab[host] = slot;
    }
  }
  return book;
}

export function encodeHostTokenBook(book: HostTokenBook): string {
  const payload: { github?: TokenSlot; gitlab?: Record<string, TokenSlot> } = {};
  if (book.github) payload.github = { token: book.github.token, modified: book.github.modified };
  const origins = Object.keys(book.gitlab).sort();
  if (origins.length) {
    payload.gitlab = {};
    for (const origin of origins) payload.gitlab[origin] = { token: book.gitlab[origin].token, modified: book.gitlab[origin].modified };
  }
  return JSON.stringify(payload);
}

async function fetchBook(database: PrivateDatabase): Promise<{ book: HostTokenBook; tag?: string } | undefined> {
  const result = await database.fetchRecords(hostTokensID);
  const record = result.records?.[0];
  const failure = result.errors?.[0];
  if (record?.serverErrorCode === 'NOT_FOUND' || record?.serverErrorCode === 'UNKNOWN_ITEM') return;
  if (failure) throw failure;
  if (record?.serverErrorCode) throw record;
  if (!record) return;
  const payload = record.fields?.payload?.value;
  if (typeof payload !== 'string') throw new Error('Invalid host token');
  return { book: parseHostTokenBook(payload), tag: record.recordChangeTag };
}

let tail: Promise<void> = Promise.resolve();

export function syncHostTokens(database: PrivateDatabase, now = Date.now()): Promise<void> {
  const run = tail.then(() => syncOnce(database, now));
  tail = run.then(() => undefined, () => undefined);
  return run;
}

async function syncOnce(database: PrivateDatabase, now: number) {
  let remote: { book: HostTokenBook; tag?: string } | undefined;
  try { remote = await fetchBook(database); }
  catch (error) {
    if (errorCode(error) === 'NOT_FOUND' || errorCode(error) === 'UNKNOWN_ITEM') remote = undefined;
    else throw error;
  }
  const merged = mergeBooks(hostTokenBook(), remote?.book, now, false);
  if (merged.writeLocal) replaceHostTokenBook(merged.book);
  if (!merged.writeRemote) return;
  const payload = encodeHostTokenBook(merged.book);
  parseHostTokenBook(payload);
  await database.saveRecords({
    recordName: hostTokensID,
    recordType,
    ...(remote?.tag ? { recordChangeTag: remote.tag } : {}),
    fields: { payload: { value: payload } },
  });
  if (merged.book.github?.token) {
    try { await database.saveRecords(hostTokenRecord('github', '', merged.book.github.token, merged.book.github.modified)); } catch { /* the payload record remains */ }
  }
  for (const [origin, slot] of Object.entries(merged.book.gitlab)) {
    if (!slot.token) continue;
    try { await database.saveRecords(hostTokenRecord('gitlab', origin, slot.token, slot.modified)); } catch { /* the payload record remains */ }
  }
}
