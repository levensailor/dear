import assert from 'node:assert/strict';
import test from 'node:test';
import { planBookmarks } from '../src/bookmarks.ts';
import { importLegacyBookmarks, legacyBookmarkNotes } from '../src/bookmarkMigration.ts';
import { hasRaindropStamp, parseRaindrop, RaindropClient, type Fetcher } from '../src/raindrop.ts';
import type { SyncNote } from '../src/raindropSync.ts';

function fakeClient(
  initialCollections: { _id: number; title: string; parent?: { $id: number } }[] = [],
  initialItems: { _id: number; title: string; link: string; collection: { $id: number } }[] = [],
) {
  let nextColId = 100;
  let nextItemId = 1000;
  const collections = [...initialCollections];
  const items = [...initialItems];
  const batchSizes: number[] = [];

  const fetcher: Fetcher = async (url, init) => {
    const method = init?.method ?? 'GET';
    const body = init?.body ? JSON.parse(String(init.body)) : undefined;

    if (method === 'GET' && url.endsWith('/collections')) {
      return new Response(JSON.stringify({ result: true, items: collections.filter(c => !c.parent) }), { status: 200 });
    }
    if (method === 'GET' && url.endsWith('/collections/childrens')) {
      return new Response(JSON.stringify({ result: true, items: collections.filter(c => !!c.parent) }), { status: 200 });
    }
    if (method === 'POST' && url.endsWith('/collection')) {
      const col = { _id: nextColId++, title: body.title, ...(body.parent ? { parent: body.parent } : {}) };
      collections.push(col);
      return new Response(JSON.stringify({ result: true, item: col }), { status: 200 });
    }
    if (method === 'GET' && url.includes('/raindrops/0')) {
      const page = Number(new URL(url).searchParams.get('page') ?? '0');
      const slice = items.slice(page * 50, (page + 1) * 50);
      return new Response(JSON.stringify({ result: true, items: slice }), { status: 200 });
    }
    if (method === 'POST' && url.endsWith('/raindrops')) {
      const incoming = body.items as { link: string; title: string; collection: { $id: number } }[];
      batchSizes.push(incoming.length);
      const created = incoming.map(row => {
        const item = { _id: nextItemId++, title: row.title, link: row.link, collection: row.collection };
        items.push(item);
        return item;
      });
      return new Response(JSON.stringify({ result: true, items: created }), { status: 200 });
    }
    return new Response(JSON.stringify({ result: false, errorMessage: `Unhandled ${method} ${url}` }), { status: 404 });
  };

  const client = new RaindropClient('test-token', { fetch: fetcher, sleep: async () => {} });
  return { client, collections, items, batchSizes };
}

function makeHost(initial: SyncNote[]) {
  const map = new Map(initial.map(n => [n.id, { ...n }]));
  return {
    map,
    notes: () => [...map.values()],
    save: async (id: string, path: string, body: string) => {
      const prev = map.get(id);
      if (prev) map.set(id, { ...prev, path, body });
    },
    uniquePath: (folder: string, base: string) => (folder ? `${folder}/${base}.md` : `${base}.md`),
  };
}

test('imports legacy notes in batches of at most 100 and preserves nested folders as collections', async () => {
  const notes: SyncNote[] = [];
  for (let i = 0; i < 105; i += 1) {
    const folder = i % 2 === 0 ? 'Bookmarks/Work/Docs' : 'Bookmarks/Personal';
    notes.push({
      id: `n-${i}`,
      path: `${folder}/Link ${i}.md`,
      body: `# Link ${i}\n\nhttps://example.com/${i}\n`,
      modified: 1000,
      trashed: false,
      editing: false,
    });
  }
  notes.push({ id: 'marker', path: 'Bookmarks/Work/_folder.md', body: '# _folder\n', modified: 1000, trashed: false, editing: false });
  notes.push({ id: 'trashed', path: '_Trash/Bookmarks/Old.md', body: '# Old\n\nhttps://old.example.com\n', modified: 1000, trashed: true, editing: false });

  const { client, collections, items, batchSizes } = fakeClient();
  const host = makeHost(notes);

  const result = await importLegacyBookmarks({ client, host });
  assert.deepEqual(result, { imported: 105, skipped: 0, collectionsCreated: 3 });
  assert.deepEqual(batchSizes, [100, 5]);
  assert.equal(items.length, 105);

  const work = collections.find(c => c.title === 'Work');
  const docs = collections.find(c => c.title === 'Docs');
  const personal = collections.find(c => c.title === 'Personal');
  assert.ok(work);
  assert.equal(docs?.parent?.$id, work._id);
  assert.ok(personal);

  const moved = host.map.get('n-0')!;
  assert.equal(moved.path, 'Raindrop/Work/Docs/Link 0.md');
  assert.equal(hasRaindropStamp(moved.body), true);
  assert.equal(parseRaindrop(moved.body).stamp?.id, '1000');
});

test('re-running import creates no duplicates', async () => {
  const { client, items } = fakeClient();
  const host = makeHost([
    { id: 'n-1', path: 'Bookmarks/Reading/Article.md', body: '# Article\n\nhttps://example.com/article\n', modified: 1000, trashed: false, editing: false },
  ]);

  const first = await importLegacyBookmarks({ client, host });
  assert.deepEqual(first, { imported: 1, skipped: 0, collectionsCreated: 1 });
  assert.equal(items.length, 1);

  const second = await importLegacyBookmarks({ client, host });
  assert.deepEqual(second, { imported: 0, skipped: 0, collectionsCreated: 0 });
  assert.equal(items.length, 1);

  host.map.set('n-dup', {
    id: 'n-dup',
    path: 'Bookmarks/Reading/Article Copy.md',
    body: '# Article\n\nhttps://example.com/article\n',
    modified: 1000,
    trashed: false,
    editing: false,
  });
  const third = await importLegacyBookmarks({ client, host });
  assert.deepEqual(third, { imported: 0, skipped: 1, collectionsCreated: 0 });
  assert.equal(items.length, 1);
});

test('declining leaves all legacy Bookmarks notes untouched', () => {
  const original: SyncNote[] = [
    { id: 'n-1', path: 'Bookmarks/Work/Spec.md', body: '# Spec\n\nhttps://example.com/spec\n', modified: 1000, trashed: false, editing: false },
  ];
  const found = legacyBookmarkNotes(original);
  assert.equal(found.length, 1);
  assert.equal(original[0].path, 'Bookmarks/Work/Spec.md');
  assert.equal(original[0].trashed, false);
  assert.equal(hasRaindropStamp(original[0].body), false);
});

test('older Chrome client does not trash or rewrite notes after retirement or migration', () => {
  const chromeNodes = [
    { id: '0', parentId: '', title: '' },
    { id: '1', parentId: '0', title: 'Work' },
    { id: '2', parentId: '1', title: 'Spec', url: 'https://example.com/spec' },
  ];
  const baseHash = 'Spec\0https://example.com/spec\0Work';

  const untouchedPlan = planBookmarks({
    nodes: chromeNodes,
    notes: [{ id: 'n-1', title: 'Spec', url: 'https://example.com/spec', parentPath: 'Work', trashed: false, modified: 1000, editing: false, marker: false }],
    links: [{ noteId: 'n-1', chromeId: '2', baseHash }],
    now: 2000,
  });
  assert.deepEqual(untouchedPlan.filter(a => a.type === 'trashNote' || a.type === 'pull' || a.type === 'deleteChrome'), []);

  const migratedPlan = planBookmarks({
    nodes: chromeNodes,
    notes: [],
    links: [{ noteId: 'n-1', chromeId: '2', baseHash }],
    now: 2000,
  });
  assert.deepEqual(migratedPlan.filter(a => a.type === 'trashNote' || a.type === 'pull'), []);
});
