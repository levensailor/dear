import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { noteKind } from '../src/cloudSchema.ts';
import { encodeHostTokenBook, mergeBooks, parseHostTokenBook } from '../src/hostTokenSync.ts';
import { exportURL, isReadwiseFolder, keptNotes, mergeReadwiseBody, parseExportPage, readwiseBody, readwiseDue, readwiseID, readwiseNoteID, runReadwiseSync, stateForKey, type ReadwiseBook, type ReadwiseDeps, type ReadwiseState } from '../src/readwise.ts';

type Fixtures = {
  bodies: { name: string; book: ReadwiseBook; body: string }[];
  merges: { name: string; existing: string; book: number; body: string }[];
};

const fixtures = JSON.parse(readFileSync(new URL('../../shared/readwise-fixtures.json', import.meta.url), 'utf8')) as Fixtures;

test('each Readwise item becomes the same markdown as on the Mac and iPhone', () => {
  for (const row of fixtures.bodies) {
    assert.equal(readwiseBody(row.book), row.body, row.name);
    assert.equal(readwiseID(row.body), row.book.user_book_id, row.name);
    assert.equal(noteKind(`Readwise/${row.name}.md`, row.body), 'readwise');
  }
});

test('a sync rewrites the highlights and keeps the text under My notes', () => {
  for (const row of fixtures.merges) {
    assert.equal(mergeReadwiseBody(row.existing, fixtures.bodies[row.book].book), row.body, row.name);
  }
  const body = readwiseBody(fixtures.bodies[0].book, 'Mine.\n');
  assert.equal(keptNotes(body), 'Mine.\n');
  assert.equal(mergeReadwiseBody(body, fixtures.bodies[0].book), body, 'an unchanged item leaves the note as it is');
});

test('one Readwise item has one note id on every client', async () => {
  const first = await readwiseNoteID(123);
  assert.match(first, /^[0-9A-F]{8}-[0-9A-F]{4}-5[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$/);
  assert.equal(await readwiseNoteID(123), first);
  assert.notEqual(await readwiseNoteID(124), first);
});

test('the export query and reply are read the way Readwise documents them', () => {
  assert.equal(exportURL({}), 'https://readwise.io/api/v2/export/');
  assert.equal(exportURL({ updatedAfter: '2026-12-01T00:00:00.000Z', includeDeleted: true, pageCursor: '42' }), 'https://readwise.io/api/v2/export/?updatedAfter=2026-12-01T00%3A00%3A00.000Z&includeDeleted=true&pageCursor=42');
  assert.equal(exportURL({ ids: [1, 2] }), 'https://readwise.io/api/v2/export/?ids=1%2C2');
  assert.deepEqual(parseExportPage({ count: 1, nextPageCursor: 99, results: [{ user_book_id: 5 }, { title: 'no id' }] }), { results: [{ user_book_id: 5 }], nextPageCursor: '99' });
  assert.equal(parseExportPage({ results: [], nextPageCursor: null }).nextPageCursor, '');
  assert.throws(() => parseExportPage({ detail: 'nope' }));
  assert.equal(isReadwiseFolder('Readwise', ['Readwise']), true);
  assert.equal(isReadwiseFolder('Readwise', []), false);
  assert.equal(isReadwiseFolder('Readwise notes', ['Readwise notes']), false);
});

type Reply = { status: number; body?: unknown; retryAfter?: string };

function fakeDeps(replies: (url: string) => Reply, now = '2026-12-23T12:00:00.000Z') {
  const urls: string[] = [];
  const waits: number[] = [];
  const deps: ReadwiseDeps = {
    fetcher: async (url, init) => {
      urls.push(url);
      assert.equal((init.headers as Record<string, string>).Authorization, 'Token secret');
      const reply = replies(url);
      return new Response(reply.body === undefined ? null : JSON.stringify(reply.body), { status: reply.status, headers: reply.retryAfter ? { 'Retry-After': reply.retryAfter } : {} });
    },
    sleep: async ms => { waits.push(ms); },
    now: () => new Date(now),
  };
  return { deps, urls, waits };
}

function memorySink() {
  const notes = new Map<number, string>();
  const trashed: number[] = [];
  const saved: ReadwiseState[] = [];
  return {
    notes, trashed, saved,
    sink: {
      upsert: async (book: ReadwiseBook) => { notes.set(book.user_book_id, mergeReadwiseBody(notes.get(book.user_book_id) ?? '', book)); },
      trash: async (id: number) => { trashed.push(id); },
      save: (state: ReadwiseState) => { saved.push(state); },
    },
  };
}

const book = (id: number, highlights: { id: number; text: string }[] = [], extra: Partial<ReadwiseBook> = {}): ReadwiseBook => ({ user_book_id: id, title: `Book ${id}`, highlights, ...extra });

test('the first sync follows pageCursor to the end and records when it started', async () => {
  const { deps, urls } = fakeDeps(url => url.includes('pageCursor=p2')
    ? { status: 200, body: { nextPageCursor: null, results: [book(2, [{ id: 20, text: 'two' }])] } }
    : { status: 200, body: { nextPageCursor: 'p2', results: [book(1, [{ id: 10, text: 'one' }])] } });
  const memory = memorySink();
  const result = await runReadwiseSync('secret', { key: 'k' }, memory.sink, deps);
  assert.deepEqual(urls, ['https://readwise.io/api/v2/export/', 'https://readwise.io/api/v2/export/?pageCursor=p2']);
  assert.equal(result.finished, true);
  assert.deepEqual([...memory.notes.keys()], [1, 2]);
  assert.deepEqual(memory.saved, [{ key: 'k', lastRun: undefined, started: '2026-12-23T12:00:00.000Z', cursor: 'p2' }, { key: 'k', lastRun: undefined, lastSync: '2026-12-23T12:00:00.000Z' }]);
});

test('an interrupted first sync picks up at the saved cursor', async () => {
  const { deps, urls } = fakeDeps(() => ({ status: 200, body: { nextPageCursor: null, results: [book(2)] } }));
  const memory = memorySink();
  await runReadwiseSync('secret', { key: 'k', started: '2026-12-22T00:00:00.000Z', cursor: 'p2' }, memory.sink, deps);
  assert.deepEqual(urls, ['https://readwise.io/api/v2/export/?pageCursor=p2']);
  assert.equal(memory.saved.at(-1)?.lastSync, '2026-12-22T00:00:00.000Z', 'the next updatedAfter is when the first run began');
});

test('a highlight split across pages stays in one note', async () => {
  const { deps } = fakeDeps(url => url.includes('pageCursor=p2')
    ? { status: 200, body: { nextPageCursor: null, results: [book(1, [{ id: 11, text: 'second' }])] } }
    : { status: 200, body: { nextPageCursor: 'p2', results: [book(1, [{ id: 10, text: 'first' }])] } });
  const memory = memorySink();
  await runReadwiseSync('secret', {}, memory.sink, deps);
  assert.match(memory.notes.get(1) ?? '', /> first\n\n> second/);
});

test('later syncs read changed items in full and send deleted items to the Trash', async () => {
  const { deps, urls } = fakeDeps(url => url.includes('updatedAfter')
    ? { status: 200, body: { nextPageCursor: null, results: [book(1, [{ id: 12, text: 'new' }]), book(3, [], { is_deleted: true })] } }
    : { status: 200, body: { nextPageCursor: null, results: [book(1, [{ id: 10, text: 'old' }, { id: 12, text: 'new' }])] } });
  const memory = memorySink();
  memory.notes.set(1, readwiseBody(book(1, [{ id: 10, text: 'old' }, { id: 11, text: 'deleted in Readwise' }]), 'Mine.\n'));
  await runReadwiseSync('secret', { key: 'k', lastSync: '2026-12-20T00:00:00.000Z' }, memory.sink, deps);
  assert.deepEqual(urls, [
    'https://readwise.io/api/v2/export/?updatedAfter=2026-12-20T00%3A00%3A00.000Z&includeDeleted=true',
    'https://readwise.io/api/v2/export/?ids=1',
  ]);
  const note = memory.notes.get(1) ?? '';
  assert.match(note, /> old\n\n> new\n/);
  assert.doesNotMatch(note, /deleted in Readwise/);
  assert.ok(note.endsWith('## My notes\nMine.\n'));
  assert.deepEqual(memory.trashed, [3]);
});

test('a 429 waits for Retry-After before asking again', async () => {
  let calls = 0;
  const { deps, waits } = fakeDeps(() => (++calls === 1 ? { status: 429, retryAfter: '7' } : { status: 200, body: { nextPageCursor: null, results: [] } }));
  const memory = memorySink();
  const result = await runReadwiseSync('secret', {}, memory.sink, deps);
  assert.equal(result.finished, true);
  assert.deepEqual(waits, [7000]);
});

test('a rejected token stops the sync without recording it as done', async () => {
  const { deps } = fakeDeps(() => ({ status: 401, body: { detail: 'Invalid token.' } }));
  const memory = memorySink();
  await assert.rejects(runReadwiseSync('secret', {}, memory.sink, deps), /rejected/);
  assert.equal(memory.saved.length, 0);
});

test('two clients syncing at once write one note per item', async () => {
  const records = new Map<string, string>();
  const client = () => ({
    upsert: async (item: ReadwiseBook) => {
      const id = await readwiseNoteID(item.user_book_id);
      await new Promise(resolve => setTimeout(resolve, Math.random() * 5));
      records.set(id, mergeReadwiseBody(records.get(id) ?? '', item));
    },
    trash: async () => {},
    save: () => {},
  });
  const reply = () => ({ status: 200, body: { nextPageCursor: null, results: [book(1, [{ id: 1, text: 'a' }]), book(2, [{ id: 2, text: 'b' }])] } });
  await Promise.all([runReadwiseSync('secret', {}, client(), fakeDeps(reply).deps), runReadwiseSync('secret', {}, client(), fakeDeps(reply).deps)]);
  assert.equal(records.size, 2);
});

test('sync state belongs to one token and runs at most every 15 minutes', () => {
  assert.deepEqual(stateForKey({ key: 'a', lastSync: 'x' }, 'b'), { key: 'b' });
  assert.deepEqual(stateForKey({ key: 'a', lastSync: 'x' }, 'a'), { key: 'a', lastSync: 'x' });
  assert.equal(readwiseDue({}, 1_000), true);
  assert.equal(readwiseDue({ lastRun: 0 + 1 }, 14 * 60_000), false);
  assert.equal(readwiseDue({ lastRun: 1 }, 15 * 60_000 + 1), true);
});

test('a Readwise token saved on one client reaches the others through iCloud', () => {
  const remote = parseHostTokenBook(encodeHostTokenBook({ gitlab: {}, readwise: { token: 'rw_token', modified: 5 } }));
  assert.deepEqual(remote.readwise, { token: 'rw_token', modified: 5 });
  const merged = mergeBooks({ gitlab: {} }, remote, 10, false);
  assert.deepEqual(merged.book.readwise, { token: 'rw_token', modified: 5 });
  assert.equal(merged.writeLocal, true);
  const revoked = mergeBooks({ gitlab: {}, readwise: { token: 'rw_token', modified: 5 } }, { gitlab: {}, readwise: { token: '', modified: 9 } }, 10, false);
  assert.deepEqual(revoked.book.readwise, { token: '', modified: 9 }, 'a revoke on another client removes it here');
});
