import assert from 'node:assert/strict';
import test from 'node:test';
import { emptySnapshot, fetchNotes, refreshNotes, type Database } from '../src/cloud.ts';
import { matchesNote } from '../src/library.ts';

const record = (id: string, path = 'Folder/Older.md') => ({ recordName: id, recordType: 'Note', fields: {
  path: { value: path }, body: { value: '# Earlier note\n\n#nested/topic\n\n- [ ] Follow up\n\n[[Later]]' },
  modified: { value: 1000 }, pinned: { value: 1 },
} });
const signal = () => new AbortController().signal;

test('reads all historical pages starting without a cursor, then applies incremental deletes', async () => {
  const tokens: (string | undefined)[] = [];
  const db: Database = { async fetchRecordZoneChanges([options]) {
    assert.equal(options.zoneID.zoneName, 'Notes');
    tokens.push(options.syncToken);
    if (!options.syncToken) return { zones: [{ records: [record('OLD')], moreComing: true, syncToken: 'page' }] };
    if (options.syncToken === 'page') return { zones: [{ records: [record('NEW')], syncToken: 'complete' }] };
    return { zones: [{ records: [{ recordName: 'NEW', deleted: true }], syncToken: 'updated' }] };
  } };
  const initial = await fetchNotes(db, emptySnapshot(), signal());
  const refreshed = await refreshNotes(db, initial, signal());
  assert.deepEqual(tokens, [undefined, 'page', 'complete']);
  assert.deepEqual([...initial.notes.keys()], ['OLD', 'NEW']);
  assert.deepEqual([...refreshed.notes.keys()], ['OLD']);
  assert.equal(refreshed.token, 'updated');
  const older = refreshed.notes.get('OLD')!;
  assert(matchesNote(older, 'tag:nested', 'Earlier'));
  assert(matchesNote(older, 'tasks', 'Follow'));
  assert(matchesNote(older, 'folder:Folder', ''));
  assert.deepEqual(older.links, ['later']);
  assert(!matchesNote(older, 'trash', ''));
});

test('zone errors and record errors never advance the snapshot', async () => {
  const before = { notes: new Map(), token: 'before' };
  await assert.rejects(fetchNotes({ async fetchRecordZoneChanges() {
    return { zones: [{ records: [record('OLD'), { recordName: 'BROKEN', serverErrorCode: 'INTERNAL_ERROR' }], syncToken: 'later' }] };
  } }, before, signal()), { serverErrorCode: 'INTERNAL_ERROR' });
  await assert.rejects(fetchNotes({ async fetchRecordZoneChanges() {
    return { zones: [{ serverErrorCode: 'ZONE_NOT_FOUND' }] };
  } }, before, signal()), { serverErrorCode: 'ZONE_NOT_FOUND' });
  assert.equal(before.token, 'before');
  assert.equal(before.notes.size, 0);
});

test('an expired cursor rebuilds from the start and a repeated page token fails', async () => {
  const before = { notes: new Map(), token: 'expired' };
  const rebuilt = await refreshNotes({ async fetchRecordZoneChanges([options]) {
    return options.syncToken ? { zones: [{ serverErrorCode: 'CHANGE_TOKEN_EXPIRED' }] } :
      { zones: [{ records: [record('OLD')], syncToken: 'new' }] };
  } }, before, signal());
  assert(rebuilt.notes.has('OLD'));
  await assert.rejects(fetchNotes({ async fetchRecordZoneChanges() {
    return { zones: [{ records: [], moreComing: true, syncToken: 'expired' }] };
  } }, before, signal()), /did not advance/);
});

test('account change discards an in-flight response', async () => {
  const session = new AbortController();
  await assert.rejects(fetchNotes({ async fetchRecordZoneChanges() {
    session.abort();
    return { zones: [{ records: [record('PRIVATE')], syncToken: 'new' }] };
  } }, emptySnapshot(), session.signal), { name: 'AbortError' });
});
