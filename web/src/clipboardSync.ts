// Copies from any Dear app. The private Dear-Clipboard-v1 record uses the DearAppearance payload
// field that already exists. A copy is never written into a note.

import { encodeClipboard, fitClipboard, loadBook, mergeClipboard, parseClipboard, replaceClipboardBook, type ClipboardBook } from './clipboard.ts';
import { clipboardRecord } from './cloudSchema.ts';
import { errorCode, type PrivateDatabase } from './cloud.ts';

export const clipboardRecordID = 'Dear-Clipboard-v1';
const recordType = 'DearAppearance';

async function fetchBook(database: PrivateDatabase): Promise<{ book: ClipboardBook; tag?: string } | undefined> {
  const result = await database.fetchRecords(clipboardRecordID);
  const record = result.records?.[0];
  const failure = result.errors?.[0];
  if (record?.serverErrorCode === 'NOT_FOUND' || record?.serverErrorCode === 'UNKNOWN_ITEM') return;
  if (failure) throw failure;
  if (record?.serverErrorCode) throw record;
  if (!record) return;
  const payload = record.fields?.payload?.value;
  if (typeof payload !== 'string') throw new Error('Invalid clipboard');
  return { book: parseClipboard(payload), tag: record.recordChangeTag };
}

let tail: Promise<void> = Promise.resolve();

export function syncClipboard(database: PrivateDatabase, now = Date.now()): Promise<void> {
  const run = tail.then(() => syncOnce(database, now));
  tail = run.then(() => undefined, () => undefined);
  return run;
}

async function syncOnce(database: PrivateDatabase, now: number) {
  let remote: { book: ClipboardBook; tag?: string } | undefined;
  try { remote = await fetchBook(database); }
  catch (error) {
    if (errorCode(error) === 'NOT_FOUND' || errorCode(error) === 'UNKNOWN_ITEM') remote = undefined;
    else throw error;
  }
  const merged = mergeClipboard(loadBook(), remote?.book, now);
  if (merged.writeLocal) replaceClipboardBook(merged.book);
  if (!merged.writeRemote) return;
  const payload = encodeClipboard(fitClipboard(merged.book));
  parseClipboard(payload);
  await database.saveRecords({
    recordName: clipboardRecordID,
    recordType,
    ...(remote?.tag ? { recordChangeTag: remote.tag } : {}),
    fields: { payload: { value: payload } },
  });
  for (const item of fitClipboard(merged.book).items) {
    if (!item.text || item.image) continue;
    try { await database.saveRecords(clipboardRecord(item.id, item.text, item.at)); } catch { /* the payload record remains */ }
  }
}
