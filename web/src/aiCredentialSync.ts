// AI provider keys entered on any Dear app. The record is the private DearAppearance type so it uses
// the payload field that already exists. The keys are not notes.

import { errorCode, type PrivateDatabase } from './cloud.ts';
import { mergeSlot } from './hostTokenSync.ts';
import { aiCredentialBook, aiProviders, encodeAICredentialBook, parseAICredentialBook, replaceAICredentialBook, type AICredentialBook } from './aiCredentials.ts';

export const aiCredentialsID = 'Dear-AI-Credentials-v1';
const recordType = 'DearAppearance';

export function mergeAICredentialBooks(local: AICredentialBook, remote: AICredentialBook | undefined, now: number, localIsSource: boolean): { book: AICredentialBook; writeLocal: boolean; writeRemote: boolean } {
  const book: AICredentialBook = {};
  let writeLocal = false;
  let writeRemote = false;
  for (const provider of aiProviders) {
    const merged = mergeSlot(local[provider], remote?.[provider], now, localIsSource);
    if (merged.slot) book[provider] = merged.slot;
    writeLocal = writeLocal || merged.writeLocal;
    writeRemote = writeRemote || merged.writeRemote;
  }
  return { book, writeLocal, writeRemote };
}

async function fetchBook(database: PrivateDatabase): Promise<{ book: AICredentialBook; tag?: string } | undefined> {
  const result = await database.fetchRecords(aiCredentialsID);
  const record = result.records?.[0];
  const failure = result.errors?.[0];
  if (record?.serverErrorCode === 'NOT_FOUND' || record?.serverErrorCode === 'UNKNOWN_ITEM') return;
  if (failure) throw failure;
  if (record?.serverErrorCode) throw record;
  if (!record) return;
  const payload = record.fields?.payload?.value;
  if (typeof payload !== 'string') throw new Error('Invalid AI credentials');
  return { book: parseAICredentialBook(payload), tag: record.recordChangeTag };
}

let tail: Promise<void> = Promise.resolve();

export function syncAICredentials(database: PrivateDatabase, now = Date.now()): Promise<void> {
  const run = tail.then(() => syncOnce(database, now));
  tail = run.then(() => undefined, () => undefined);
  return run;
}

async function syncOnce(database: PrivateDatabase, now: number) {
  let remote: { book: AICredentialBook; tag?: string } | undefined;
  try { remote = await fetchBook(database); }
  catch (error) {
    if (errorCode(error) === 'NOT_FOUND' || errorCode(error) === 'UNKNOWN_ITEM') remote = undefined;
    else throw error;
  }
  const merged = mergeAICredentialBooks(aiCredentialBook(), remote?.book, now, false);
  if (merged.writeLocal) replaceAICredentialBook(merged.book);
  if (!merged.writeRemote) return;
  const payload = encodeAICredentialBook(merged.book);
  parseAICredentialBook(payload);
  await database.saveRecords({
    recordName: aiCredentialsID,
    recordType,
    ...(remote?.tag ? { recordChangeTag: remote.tag } : {}),
    fields: { payload: { value: payload } },
  });
}
